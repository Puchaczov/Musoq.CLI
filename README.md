# Musoq CLI installation

This repository distributes release archives that bundle the Musoq core engine with
**Musoq.Server & CLI**. The server and CLI source code is still private. The core engine
is open source and maintained in the [Musoq repository](https://github.com/Puchaczov/Musoq).

Musoq runs SQL against files and other data sources using an embedded local
server. Keep the server on localhost. Optional plugins may require additional
software, credentials or network access. Review the services a plugin or
model uses before giving it access to private data.

**Queries can remain on disk.** The [privacy policy](PRIVACY.md) explains
query history, failure records, logs, external services and how to remove
local data. For help, [open an issue](https://github.com/Puchaczov/Musoq.CLI/issues)
with a synthetic example.

This repository also contains the supported installation and removal scripts for the Musoq CLI.
When installing a new version, the installer downloads a platform archive from
[GitHub Releases](https://github.com/Puchaczov/Musoq.CLI/releases), verifies the asset's
published SHA-256 digest, and then replaces the system installation.

## Supported installation targets

| Platform | Release archive |
| --- | --- |
| Windows x64 | `Musoq-win-x64.zip` |
| Linux x64 (glibc, including WSL) | `Musoq-linux-x64.zip` |
| Linux ARM64 (glibc) | `Musoq-linux-arm64.zip` |
| Alpine Linux x64 | `Musoq-alpine-x64.zip` |

The selected release must include the archive for your platform.

## Install on Windows

Run 64-bit Windows PowerShell 5.1 or PowerShell 7 as Administrator to install the latest stable release.

```powershell
$installer = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1
& ([scriptblock]::Create($installer))
```

Download the script before passing a prerelease channel.

```powershell
$installer = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1
& ([scriptblock]::Create($installer)) -Channel alpha
```

To install an exact version, enter its release tag when prompted.

```powershell
$version = Read-Host 'Published Musoq release version'
if ($version) {
    $installer = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1
    & ([scriptblock]::Create($installer)) -Version $version
}
```

## Install on Linux

The scripts require Bash, `curl`, `jq`, `unzip`, `pgrep`, `stat`, a SHA-256 tool (`sha256sum` or `shasum`),
and CA certificates. Use `sudo` for the package, install, and removal commands. In a root shell,
omit `sudo`.

On Ubuntu or Debian, install the prerequisites with APT.

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl jq procps unzip
```

On Alpine, use `apk`.

```bash
sudo apk add --no-cache bash ca-certificates curl jq unzip
```

From the root of a checkout of this repository, install the latest stable release.

```bash
sudo bash scripts/bash/install.sh
```

Select a prerelease channel.

```bash
sudo bash scripts/bash/install.sh --channel alpha
```

To install an exact version, enter its release tag when prompted.

```bash
if read -r -p 'Published Musoq release version: ' version && [[ -n "$version" ]]; then
    sudo bash scripts/bash/install.sh --version "$version"
fi
```

## Versions and channels

The default selection is GitHub's latest stable release. Supported channels are `stable`, `alpha`,
`beta`, and `rc`. A prerelease channel selects the highest published version in that track.

Version and channel selectors are mutually exclusive. Changing channels may intentionally
install a numerically older release. Rerun the installer with the same channel to update
within that track.

## Verify an installation

On Linux, create the local application-data directory as the user who will run Musoq. The server
uses this directory for settings and logs. This step matters on fresh WSL and container accounts.

```bash
mkdir -p "${XDG_DATA_HOME:-$HOME/.local/share}"
```

From a new terminal, check the installed version, execute a query, and run diagnostics.

```text
musoq --version
musoq run 'SELECT 1 AS Value FROM system.dual()' --hint sql --format json
musoq doctor
```

The version should match the selected release, and the query should return a JSON array with one
object, `{"Value":1}`.

## Read the bundled manual

The CLI archive includes the manual for that release, covering commands, configuration, MCP
resources, and tool REST endpoints.

```text
musoq manual
musoq manual list
musoq manual commands --path run
```

Pass a topic from the list to `musoq manual show` to read it.

## Integrity behavior

The installer requires a SHA-256 digest for the exact platform asset selected from the GitHub
release. It rejects missing, malformed, or mismatched digests. A failed download or verification
preserves the current installation.

For releases that include `Musoq.Host`, keep the entire distribution together. The
Bash and PowerShell installers check the paired binaries against `musoq.pair.json`
and check for the runtime configuration and dependency files. On Linux, both
`Musoq` and `Musoq.Host` need mode `0755`. Rerunning the installer for the same
version repairs a missing or mismatched companion even when `musoq --version` works.

If the installer cannot stop an application using this installation, close it and
retry. If rollback fails, keep the backup directory named in the error until you
have restored the previous installation.

On Linux, the installer writes to `/opt/Musoq` and creates the `musoq` and `Musoq` symlinks in
`/usr/local/bin`. On Windows, it writes to `%ProgramFiles%\Musoq` and adds that directory to the
machine `PATH`.

## Manage history, diagnostics and caches

These commands describe the next CLI build. In **0.40.1 and 0.40.5**,
`set log-path` can report success while history continues in the original CSV.
Check the [privacy policy](PRIVACY.md) before sharing queries or logs.

```powershell
musoq set query-log-path ./history.csv
musoq set diagnostic-log-path ./diagnostics
musoq quit --wait 20
musoq cache list
musoq cache purge all --dry-run --format json
```

Relative paths start in the working directory. For an installation-scoped
instance, choose paths inside its state directory. History changes apply to
subsequent operations. Diagnostics change at the next server start. Use
`musoq clear query-log-path` or `musoq clear diagnostic-log-path` to restore
defaults. The old `set log-path` and `clear log-path` commands control history.
Changing a destination leaves the previous files in place.

Review the estimate before running `musoq cache purge all`. To narrow cleanup,
replace `all` with `compiled-queries`, `datasources`, `registry` or `documentation`.
Use `--force` to skip confirmation and `--progress` to follow the operation.
Queries may recompile. Removing downloads or registry files can interrupt
offline installs. Cache cleanup preserves installed providers, local imports,
settings, history, diagnostic logs, failure archives, watches and investigations.

## Remove the Musoq CLI

The scripts below remove script-managed installations. For a portable
WinGet installation, use `winget uninstall --id Puchaczov.Musoq --exact`.
Uninstalling the program can leave settings, history and workspaces behind.

On Windows, run PowerShell as Administrator.

```powershell
$remover = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1
& ([scriptblock]::Create($remover))
```

On Linux, run the remover from the root of the checkout.

```bash
sudo bash scripts/bash/remove.sh
```

Normal removal deletes the system installation and managed path or symlink entries. It preserves
per-user configuration and data.

On Windows, `-Purge` also deletes `%APPDATA%\Musoq` and `%USERPROFILE%\.musoq`.
The updated script in this checkout also removes recognized settings, logs
and cache files under `%LOCALAPPDATA%\Musoq` and verified legacy artifacts in
`%TEMP%\Server`. The downloaded script below follows the published main branch.
Check for retained files, especially custom paths and other instances. Review the
[data removal instructions](PRIVACY.md#how-to-find-and-remove-local-records)
before using purge, particularly if you share data across installations.

```powershell
$remover = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1
& ([scriptblock]::Create($remover)) -Purge
```

On Linux, `--purge` also deletes the invoking user's `~/.musoq` and `~/.config/musoq` directories,
plus any legacy data at `/usr/share/Musoq`.

```bash
sudo bash scripts/bash/remove.sh --purge
```

## Contributing

If you change an installer or removal script, follow the [installer testing guide](tests/README.md).

## License

See [LICENSE](LICENSE).
