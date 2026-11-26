export const platforms = [
    { name: '@musoq/win32-x64', asset: 'Musoq-win-x64.zip', os: 'win32', cpu: 'x64', executable: 'Musoq.exe' },
    { name: '@musoq/linux-x64', asset: 'Musoq-linux-x64.zip', os: 'linux', cpu: 'x64', libc: 'glibc', executable: 'Musoq' },
    { name: '@musoq/linux-arm64', asset: 'Musoq-linux-arm64.zip', os: 'linux', cpu: 'arm64', libc: 'glibc', executable: 'Musoq' },
    { name: '@musoq/linux-x64-musl', asset: 'Musoq-alpine-x64.zip', os: 'linux', cpu: 'x64', libc: 'musl', executable: 'Musoq' },
];
