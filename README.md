# Musoq CLI installation

This repository distributes release archives that bundle the Musoq core engine with
**Musoq.Server & CLI**. The server and CLI source code is still private. The core engine
is open source and maintained in the [Musoq repository](https://github.com/Puchaczov/Musoq).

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

The scripts require Bash, `curl`, `jq`, `unzip`, `pgrep`, a SHA-256 tool (`sha256sum` or `shasum`),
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

On Linux, the installer writes to `/opt/Musoq` and creates the `musoq` and `Musoq` symlinks in
`/usr/local/bin`. On Windows, it writes to `%ProgramFiles%\Musoq` and adds that directory to the
machine `PATH`.

## Remove the Musoq CLI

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

```powershell
$remover = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1
& ([scriptblock]::Create($remover)) -Purge
```

On Linux, `--purge` also deletes the invoking user's `~/.musoq` and `~/.config/musoq` directories,
plus any legacy data at `/usr/share/Musoq`.

```bash
sudo bash scripts/bash/remove.sh --purge
```

## Test installer changes

Run the test suites that apply to the changed scripts from the repository root.

```powershell
.\tests\powershell\Installer.Tests.ps1
.\tests\powershell\Remover.Tests.ps1
```

```bash
bash tests/bash/installer-tests.sh
bash tests/bash/remover-tests.sh
```

The tests use fixture data and temporary directories for release selection, integrity, and
installation and removal checks.

## License

See [LICENSE](LICENSE).
