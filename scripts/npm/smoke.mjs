import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createReadStream } from 'node:fs';
import { mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { npmCommand } from './npm-command.mjs';
import { platforms } from './platforms.mjs';
import { hashFile, launcherName, tagFor } from './release.mjs';

async function packageFiles(directory, receipt) {
    const { version, tag, packages } = receipt;
    assert.equal(tag, tagFor(version));
    assert.deepEqual(packages.map(({ name }) => name), [...platforms.map(({ name }) => name), launcherName]);
    const records = new Map();
    for (const entry of packages) {
        const file = join(directory, entry.filename);
        assert.equal((await stat(file)).size, entry.size);
        assert.equal(`sha512-${await hashFile(file, 'sha512', 'base64')}`, entry.integrity);
        const meta = JSON.parse(execFileSync('tar', ['-xOzf', file, 'package/package.json'], { encoding: 'utf8' }));
        assert.equal(meta.name, entry.name);
        assert.equal(meta.version, version);
        assert.equal(meta.scripts, undefined);
        assert.equal(meta.license, 'MIT');
        assert.equal(meta.publishConfig.access, 'public');
        const platform = platforms.find(({ name }) => name === meta.name);
        if (platform) {
            assert.deepEqual(meta.os, [platform.os]);
            assert.deepEqual(meta.cpu, [platform.cpu]);
            assert.deepEqual(meta.libc, platform.libc ? [platform.libc] : undefined);
            assert.deepEqual(meta.files, ['native/']);
        } else {
            assert.deepEqual(meta.bin, { musoq: 'musoq.mjs' });
            assert.deepEqual(meta.optionalDependencies, Object.fromEntries(platforms.map(({ name }) => [name, version])));
            assert.deepEqual(meta.engines, { node: '>=22.14.0', npm: '>=11' });
        }
        records.set(entry.name, { file, meta, integrity: entry.integrity, size: entry.size });
    }
    return records;
}

function listen(records, version, tag) {
    let origin;
    const server = createServer((req, res) => {
        const path = decodeURIComponent(new URL(req.url, origin).pathname).slice(1);
        if (path.startsWith('tarballs/')) {
            const record = records.get(path.slice('tarballs/'.length));
            if (record) {
                res.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Content-Length': record.size });
                const stream = createReadStream(record.file);
                stream.on('error', error => res.destroy(error));
                res.on('close', () => stream.destroy());
                stream.pipe(res);
                return;
            }
        }
        const record = records.get(path);
        if (!record) {
            res.writeHead(404).end();
            return;
        }
        const manifest = {
            ...record.meta,
            dist: { integrity: record.integrity, tarball: `${origin}/tarballs/${encodeURIComponent(path)}` },
        };
        res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({
            name: path, 'dist-tags': { [tag]: version }, versions: { [version]: manifest },
        }));
    });
    return new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(0, '127.0.0.1', () => {
            origin = `http://127.0.0.1:${server.address().port}`;
            resolve({ server, origin });
        });
    });
}

async function runtime(records, version, tag, publicInstall) {
    const scratch = await mkdtemp(join(tmpdir(), 'mq-npm-'));
    let server;
    try {
        let origin = 'https://registry.npmjs.org';
        if (!publicInstall) ({ server, origin } = await listen(records, version, tag));
        const userConfig = join(scratch, 'user.npmrc');
        const globalConfig = join(scratch, 'global.npmrc');
        await Promise.all([writeFile(userConfig, ''), writeFile(globalConfig, '')]);
        const env = Object.fromEntries(Object.entries(process.env)
            .filter(([name]) => !/^(npm_config_|node_auth_token$|node_path$|npm_token$|musoq_|kestrel__)/i.test(name)));
        Object.assign(env, {
            npm_config_userconfig: userConfig,
            npm_config_globalconfig: globalConfig,
            npm_config_registry: origin,
            npm_config_cache: join(scratch, 'cache'),
            npm_config_prefix: join(scratch, 'prefix'),
            npm_config_ignore_scripts: 'true',
            npm_config_audit: 'false',
            npm_config_fund: 'false',
            npm_config_update_notifier: 'false',
            npm_config_fetch_retries: '0',
            NO_PROXY: 'localhost,127.0.0.1',
        });
        const [npmExecutable, npmArgs] = npmCommand();
        const script = fileURLToPath(new URL('smoke_runtime.py', import.meta.url));
        const python = process.platform === 'win32' ? 'python' : 'python3';
        const child = spawn(python, [script, launcherName, version, scratch, process.execPath, npmExecutable, ...npmArgs], {
            cwd: scratch, env, stdio: 'inherit',
        });
        const exitCode = await new Promise((resolve, reject) => {
            child.once('error', reject);
            child.once('exit', resolve);
        });
        assert.equal(exitCode, 0, 'Runtime smoke tests failed');
    } finally {
        if (server) {
            server.closeAllConnections();
            await new Promise(resolve => server.close(resolve));
        }
        await rm(scratch, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
    }
}

async function main() {
    const [folder, mode, ...extra] = process.argv.slice(2);
    if (!folder || extra.length || ![undefined, '--static', '--public'].includes(mode)) {
        throw new Error('Usage: node scripts/npm/smoke.mjs <package-directory> [--static|--public]');
    }
    const directory = resolve(folder);
    const receipt = JSON.parse(await readFile(join(directory, 'receipt.json'), 'utf8'));
    const records = await packageFiles(directory, receipt);
    console.log(`Verified all five tarballs for ${receipt.version}`);
    if (mode !== '--static') await runtime(records, receipt.version, receipt.tag, mode === '--public');
}

main().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
