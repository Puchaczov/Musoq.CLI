import { spawnSync } from 'node:child_process';
import { readFile, stat, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout } from 'node:timers/promises';
import { npmCommand } from './npm-command.mjs';
import { platforms } from './platforms.mjs';
import { compareVersions, hashFile, launcherName, registry, repository, request, tagFor } from './release.mjs';

async function checkArchive(directory, version, entry, expected) {
    const filename = `${expected.replace(/^@/, '').replace('/', '-')}-${version}.tgz`;
    if (entry?.name !== expected || entry.filename !== filename) {
        throw new Error(`Expected receipt entry for ${expected}@${version}`);
    }
    const file = join(directory, filename);
    if ((await stat(file)).size !== entry.size || `sha512-${await hashFile(file, 'sha512', 'base64')}` !== entry.integrity) {
        throw new Error(`Tarball does not match the receipt: ${filename}`);
    }
}

async function registryState(name, version, tag) {
    const url = `${registry}/${encodeURIComponent(name)}`;
    const headers = { Accept: 'application/vnd.npm.install-v1+json', 'Cache-Control': 'no-cache' };
    const response = await request(url, { headers }, true);
    if (response.status === 404) return {};
    const metadata = await response.json();
    return { published: metadata.versions?.[version], tagged: metadata['dist-tags']?.[tag] };
}

function checkRegistry(entry, version, tag, state) {
    if (state.tagged && compareVersions(version, state.tagged) < 0) {
        throw new Error(`${entry.name}@${tag} already points to newer version ${state.tagged}`);
    }
    if (!state.published) return false;
    if (state.published.dist.integrity !== entry.integrity) {
        throw new Error(`Registry integrity conflict for ${entry.name}@${version}`);
    }
    if (state.tagged !== version) {
        throw new Error(`${entry.name}@${version} is present but ${tag} is ${state.tagged ?? 'missing'}`);
    }
    return true;
}

function publish(file, tag) {
    const [executable, args] = npmCommand(
        'publish', file, '--access=public', `--tag=${tag}`, '--ignore-scripts', `--registry=${registry}`,
        `--@musoq:registry=${registry}`,
    );
    const result = spawnSync(executable, args, { stdio: 'inherit' });
    if (result.error) throw result.error;
    return result.status;
}

async function waitForRegistry(entry, version, tag) {
    const deadline = Date.now() + 120_000;
    do {
        if (checkRegistry(entry, version, tag, await registryState(entry.name, version, tag))) return;
        await setTimeout(2000);
    } while (Date.now() < deadline);
    throw new Error(`${entry.name}@${version} did not become visible on npm. Keep the tarballs for recovery.`);
}

async function main() {
    const [version, folder, mode, ...extra] = process.argv.slice(2);
    if (!version || !folder || extra.length || (mode !== undefined && mode !== '--publish')) {
        throw new Error('Usage: node scripts/npm/publish.mjs <version> <package-directory> [--publish]');
    }

    const directory = resolve(folder);
    const tag = tagFor(version);
    const receipt = JSON.parse(await readFile(join(directory, 'receipt.json'), 'utf8'));
    const names = [...platforms.map(({ name }) => name), launcherName];
    if (receipt.version !== version || receipt.tag !== tag || receipt.packages.length !== names.length
        || receipt.release !== `https://github.com/${repository}/releases/tag/${version}`) {
        throw new Error(`Receipt does not identify the complete release ${version}`);
    }

    for (const [index, entry] of receipt.packages.entries()) {
        await checkArchive(directory, version, entry, names[index]);
        const current = await registryState(entry.name, version, tag);
        const present = checkRegistry(entry, version, tag, current);
        console.log(`${entry.name}@${version}: ${present ? 'verified on npm' : 'ready to publish'}`);
    }
    if (mode !== '--publish') return;

    for (const entry of receipt.packages) {
        if (!checkRegistry(entry, version, tag, await registryState(entry.name, version, tag))) {
            const status = publish(join(directory, entry.filename), tag);
            if (status !== 0) {
                // A failed client can leave a completed registry write. Recovery must recheck integrity.
                throw new Error(`npm publish exited with ${status} for ${entry.name}. Keep the exact tarballs for recovery.`);
            }
            await waitForRegistry(entry, version, tag);
        }
        console.log(`Verified ${entry.name}@${version} on npm as ${tag}`);
    }
    await writeFile(join(directory, 'publication.json'), `${JSON.stringify(receipt, null, 2)}\n`);
}

main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
