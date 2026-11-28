import { execFileSync } from 'node:child_process';
import { createWriteStream } from 'node:fs';
import { chmod, copyFile, mkdir, mkdtemp, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';
import { platforms } from './platforms.mjs';
import { hashFile, launcherName, registry, repository, request, tagFor } from './release.mjs';

const here = fileURLToPath(new URL('.', import.meta.url));
const json = value => `${JSON.stringify(value, null, 2)}\n`;

async function releaseFor(version) {
    const token = process.env.GITHUB_TOKEN;
    const headers = {
        Accept: 'application/vnd.github+json',
        ...(token && { Authorization: `Bearer ${token}` }),
    };
    const endpoint = `https://api.github.com/repos/${repository}/releases/tags/${version}`;
    const release = await (await request(endpoint, { headers })).json();
    if (release.tag_name !== version || release.draft || release.prerelease !== (tagFor(version) === 'next')) {
        throw new Error(`Expected a published GitHub release for ${version}`);
    }
    if (release.assets.length !== platforms.length) {
        throw new Error(`Expected exactly ${platforms.length} CLI ZIPs for ${version}`);
    }
    return release;
}

function assetFor(release, platform) {
    const assets = release.assets.filter(asset => asset.name === platform.asset);
    const asset = assets[0];
    const url = `https://github.com/${repository}/releases/download/${release.tag_name}/${platform.asset}`;
    if (assets.length !== 1 || asset.state !== 'uploaded' || !/^sha256:[a-f0-9]{64}$/.test(asset.digest)
        || !Number.isSafeInteger(asset.size) || asset.size <= 0 || asset.browser_download_url !== url) {
        throw new Error(`Missing or invalid GitHub asset: ${platform.asset}`);
    }
    return asset;
}

async function download(asset, file) {
    const response = await request(asset.browser_download_url);
    await pipeline(Readable.fromWeb(response.body), createWriteStream(file, { flags: 'wx' }));
    if ((await stat(file)).size !== asset.size || `sha256:${await hashFile(file)}` !== asset.digest) {
        throw new Error(`GitHub asset size or SHA-256 mismatch: ${asset.name}`);
    }
}

function archive(command, ...args) {
    execFileSync('python3', [join(here, 'archive.py'), command, ...args], { stdio: 'inherit' });
}

async function pack(directory, out, metadata) {
    await writeFile(join(directory, 'package.json'), json({
        ...metadata,
        license: 'MIT',
        repository: { type: 'git', url: `git+https://github.com/${repository}.git`, directory: 'scripts/npm' },
        homepage: `https://github.com/${repository}`,
        publishConfig: { access: 'public', registry },
    }));
    const results = JSON.parse(execFileSync('npm', [
        'pack', '--json', '--ignore-scripts', '--umask=022', '--pack-destination', out, directory,
    ], { encoding: 'utf8' }));
    const [result] = results;
    const integrity = `sha512-${await hashFile(join(out, result.filename), 'sha512', 'base64')}`;
    if (results.length !== 1 || result.name !== metadata.name || result.version !== metadata.version
        || result.integrity !== integrity || (await stat(join(out, result.filename))).size !== result.size) {
        throw new Error(`npm pack returned unexpected metadata for ${metadata.name}`);
    }
    console.log(`Packed ${result.name}@${result.version} (${result.size} bytes)`);
    return { name: result.name, filename: result.filename, integrity, size: result.size };
}

async function packPlatform(release, platform, stage, out) {
    const { name, os, cpu, libc, executable } = platform;
    const asset = assetFor(release, platform);
    const archivePath = join(stage, asset.name);
    const directory = join(stage, name.split('/')[1]);
    const native = join(directory, 'native');
    console.log(`Downloading ${asset.name}`);
    await download(asset, archivePath);
    await mkdir(native, { recursive: true });
    archive('extract', archivePath, native, os);
    await writeFile(join(directory, 'README.md'),
        `# ${name}\n\nMusoq CLI ${release.tag_name} for ${[os, cpu, libc].filter(Boolean).join('/')}. Install \`${launcherName}\` to use this package.\n`);
    const packed = await pack(directory, out, {
        name, version: release.tag_name, description: `Musoq CLI native files for ${name}`,
        os: [os], cpu: [cpu], ...(libc && { libc: [libc] }), files: ['native/'],
    });
    archive('verify', archivePath, join(out, packed.filename), os, executable, cpu);
    await rm(archivePath);
    await rm(directory, { recursive: true });
    return { ...packed, asset: { name: asset.name, size: asset.size, digest: asset.digest } };
}

async function packLauncher(version, stage, out) {
    const directory = join(stage, 'launcher');
    await mkdir(directory);
    for (const filename of ['musoq.mjs', 'platforms.mjs', 'README.md']) {
        await copyFile(join(here, filename), join(directory, filename));
    }
    await copyFile(join(here, '..', '..', 'LICENSE'), join(directory, 'LICENSE'));
    await chmod(join(directory, 'musoq.mjs'), 0o755);
    return pack(directory, out, {
        name: launcherName, version, description: 'Run Musoq SQL queries from the command line',
        bin: { musoq: 'musoq.mjs' }, files: ['musoq.mjs', 'platforms.mjs'],
        engines: { node: '>=22.14.0', npm: '>=11' },
        optionalDependencies: Object.fromEntries(platforms.map(({ name }) => [name, version])),
    });
}

async function main() {
    const [version, destination, ...extra] = process.argv.slice(2);
    if (!version || extra.length || process.platform !== 'linux') {
        throw new Error('Usage on Linux: node scripts/npm/pack.mjs <release-version> [output-directory]');
    }
    const tag = tagFor(version);
    const release = await releaseFor(version);
    // Validate the complete release before downloading any of its assets.
    for (const platform of platforms) assetFor(release, platform);
    const out = resolve(destination ?? `.artifacts/npm/${version}`);
    await mkdir(resolve(out, '..'), { recursive: true });
    await mkdir(out);
    const stage = await mkdtemp(join(tmpdir(), 'musoq-npm-'));
    try {
        const packages = [];
        for (const platform of platforms) {
            packages.push(await packPlatform(release, platform, stage, out));
        }
        packages.push(await packLauncher(version, stage, out));
        await writeFile(join(out, 'receipt.json'), json({ version, tag, release: release.html_url, packages }));
    } finally {
        await rm(stage, { recursive: true, force: true });
    }
}

main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
