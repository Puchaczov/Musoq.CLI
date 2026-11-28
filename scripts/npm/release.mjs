import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';

export const repository = 'Puchaczov/Musoq.CLI';
export const registry = 'https://registry.npmjs.org';
export const launcherName = '@musoq/cli';
const versionPattern = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/;
const numeric = /^[0-9]+$/;

function parse(version) {
    const match = versionPattern.exec(version);
    const suffix = match?.[4]?.split('.') ?? [];
    if (!match || suffix.some(part => numeric.test(part) && part.length > 1 && part.startsWith('0'))) {
        throw new Error(`Expected an exact release version, got ${version}`);
    }
    return { core: match.slice(1, 4), suffix };
}

export function tagFor(version) {
    return parse(version).suffix.length === 0 ? 'latest' : 'next';
}

function compareInteger(left, right) {
    return BigInt(left) < BigInt(right) ? -1 : Number(left !== right);
}

export function compareVersions(left, right) {
    const a = parse(left);
    const b = parse(right);
    for (let i = 0; i < a.core.length; i++) {
        const comparison = compareInteger(a.core[i], b.core[i]);
        if (comparison) return comparison;
    }
    if (!a.suffix.length || !b.suffix.length) {
        return Number(!a.suffix.length) - Number(!b.suffix.length);
    }

    for (let i = 0; i < Math.min(a.suffix.length, b.suffix.length); i++) {
        const x = a.suffix[i];
        const y = b.suffix[i];
        if (x === y) continue;
        if (numeric.test(x) && numeric.test(y)) return compareInteger(x, y);
        if (numeric.test(x) !== numeric.test(y)) return numeric.test(x) ? -1 : 1;
        return x < y ? -1 : 1;
    }
    return a.suffix.length - b.suffix.length;
}

export async function hashFile(filename, algorithm = 'sha256', encoding = 'hex') {
    const hash = createHash(algorithm);
    for await (const chunk of createReadStream(filename)) {
        hash.update(chunk);
    }
    return hash.digest(encoding);
}

export async function request(url, options = {}, allowMissing = false) {
    const response = await fetch(url, { signal: AbortSignal.timeout(300_000), ...options });
    if (!response.ok && !(allowMissing && response.status === 404)) {
        throw new Error(`${response.status} ${response.statusText} from ${url}`);
    }
    return response;
}
