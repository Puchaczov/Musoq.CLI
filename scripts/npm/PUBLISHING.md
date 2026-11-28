# Publishing Musoq to npm

The inputs are the four CLI ZIPs from one public [Musoq.CLI release](https://github.com/Puchaczov/Musoq.CLI/releases).
The npm version is the exact release tag. Stable versions use `latest`, and
prereleases use `next`.

The native package ships one root settings file, `native/appsettings.json`.
For older release ZIPs with a separate `appsettings.Production.json`, the
packer uses those production bytes as `native/appsettings.json` and verifies
the packaged contents against the original release ZIP.

On Linux with Node.js 24.22.3, its bundled npm, and Python 3.11 or later, run
from the repository root:

```sh
node scripts/npm/pack.mjs 0.40.1 .artifacts/npm-0.40.1
node scripts/npm/smoke.mjs .artifacts/npm-0.40.1
node scripts/npm/publish.mjs 0.40.1 .artifacts/npm-0.40.1
```

The final command checks npm availability, tarball integrity, and channel
state. The pack directory must be new. Keep the tarballs and `receipt.json`
together. The GitHub workflow also runs the smoke check on Windows and Alpine.
The Linux ARM64 archive is checked statically.

## First publication

1. Run **Package and publish Musoq to npm** with the release version and
   publishing disabled. Retain the `npm-tarballs` artifact from the successful
   run locally before the one-day hosted retention expires.
2. Confirm access to the npm `@musoq` scope and the availability of the
   `@musoq/cli` launcher. Sign in with the maintainer account using npm's 2FA flow.
3. In an approved publication session, publish the retained tarballs with
   `node scripts/npm/publish.mjs 0.40.1 <package-directory> --publish`. The command
   checks every package before publishing. It verifies each platform package
   on npm and then publishes the launcher.
4. Run `node scripts/npm/smoke.mjs <package-directory> --public` against the public npm
   registry and confirm the documented installation commands.

## Later releases

In the GitHub `npm-publish` environment, set `Puchaczov` as a required reviewer.
Leave **Prevent self-review** unchecked so the owner can dispatch a run and then
approve it separately. Clear **Allow administrators to bypass configured
protection rules**. Under **Selected branches and tags**, add one **Branch** rule
for `main`. Verify these settings before granting npm publishing access.

For each of the five npm packages, configure Trusted Publishing for owner
`Puchaczov`, repository `Musoq.CLI`, workflow `publish-npm.yml`, and environment
`npm-publish`. Allow `npm publish`.
Set up the trust connections when the next release is ready because npm
requires a successful first trusted publish within two days.

Dispatch **Package and publish Musoq to npm** on `main` with the exact
release version and publishing enabled. The workflow packs the release and runs
the three platform checks. Approve the `npm-publish` deployment after those
checks pass. The publish job uses GitHub Actions OIDC to publish the tested
tarballs. The `verify-public` job checks the public installation on a fresh
runner with read-only repository access and no OIDC publishing permission.

On partial failure, retain the run's exact tarballs. The publisher skips
versions with matching integrity and the expected channel tag. An integrity
conflict or a newer channel version stops publication. To resume the
automated path while its artifact is available, rerun the failed publish job
and approve the environment again. If only `verify-public` fails, rerun that job
after diagnosing the failure. For a manual first release, rerun the publication
command with the same tarballs after checking the registry.
