#!/usr/bin/env node
import { spawn } from 'node:child_process';
import { createRequire } from 'node:module';
import { constants } from 'node:os';
import { dirname, join } from 'node:path';
import { platforms } from './platforms.mjs';

function fail(message) {
    console.error(`musoq: ${message}`);
    process.exitCode = 1;
}

function main() {
    let libc;
    if (process.platform === 'linux') {
        process.report.excludeEnv = true;
        libc = process.report.getReport().header.glibcVersionRuntime ? 'glibc' : 'musl';
    }

    const platform = platforms.find(({ os, cpu, libc: family }) =>
        os === process.platform && cpu === process.arch && family === libc);
    if (!platform) {
        fail(`Unsupported platform: ${[process.platform, process.arch, libc].filter(Boolean).join('/')}`);
        return;
    }

    const require = createRequire(import.meta.url);
    let manifest;
    try {
        manifest = require.resolve(`${platform.name}/package.json`);
    } catch (error) {
        if (error.code !== 'MODULE_NOT_FOUND') {
            throw error;
        }
        fail(`Missing ${platform.name}. Reinstall musoq with optional dependencies enabled (--include=optional).`);
        return;
    }

    if (require(manifest).version !== require('./package.json').version) {
        fail(`Version mismatch for ${platform.name}. Reinstall musoq and its optional dependencies.`);
        return;
    }

    const executable = join(dirname(manifest), 'native', platform.executable);
    const child = spawn(executable, process.argv.slice(2), { stdio: 'inherit' });
    const signals = process.platform === 'win32' ? ['SIGINT', 'SIGBREAK'] : ['SIGINT', 'SIGTERM'];
    const onWindowsConsoleSignal = () => {
        // The native child receives the same Windows console event directly.
    };
    const handlers = signals.map(signal => {
        const handler = process.platform === 'win32' ? onWindowsConsoleSignal : () => child.kill(signal);
        process.on(signal, handler);
        return [signal, handler];
    });

    child.once('error', error => fail(`Could not start ${executable}: ${error.message}`));
    child.once('close', (code, signal) => {
        for (const [name, handler] of handlers) {
            process.off(name, handler);
        }
        if (code !== null) {
            process.exitCode = code;
        } else if (signal) {
            process.exitCode = 128 + constants.signals[signal];
        }
    });
}

main();
