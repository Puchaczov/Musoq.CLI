import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';

export function npmCommand(...args) {
    const cli = process.env.npm_execpath;
    if (cli) return [process.execPath, [cli, ...args]];
    if (process.platform === 'win32') {
        const bundled = join(dirname(process.execPath), 'node_modules', 'npm', 'bin', 'npm-cli.js');
        if (!existsSync(bundled)) {
            throw new Error('Run this command with npm --prefix scripts/npm run to locate npm-cli.js.');
        }
        return [process.execPath, [bundled, ...args]];
    }
    return ['npm', args];
}
