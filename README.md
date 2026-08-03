# Musoq CLI installation

This repository contains the supported installation and removal scripts for the Musoq CLI.
The scripts select a GitHub release for the requested platform, verify its published SHA-256
digest, and replace the system installation only after verification succeeds.

For command behavior, configuration, automation contracts, MCP resources, and tool REST
endpoints, use the [Musoq CLI user manual](https://puchaczov.github.io/Musoq.Website/manual/latest/).
The installed executable also includes the same manual:

```text
musoq manual
musoq manual list
musoq manual show first-query
musoq manual commands --path run
```

## Supported installation targets

- Windows with PowerShell
- Linux with a POSIX-compatible shell
- Intel macOS with a POSIX-compatible shell

The installer writes the executable to a system-owned installation directory. Musoq
configuration, plugins, scripts, tools, caches, and state remain per-user.

## Install on Windows

Run PowerShell as Administrator, then install the latest stable release:

```powershell
irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1 | iex
```

To select a prerelease channel, download the script before passing parameters:

```powershell
$installer = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1
& ([scriptblock]::Create($installer)) -Channel alpha
```

To install an exact published version:

```powershell
$installer = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/install.ps1
& ([scriptblock]::Create($installer)) -Version 0.40.0-alpha.1
```

## Install on Linux or Intel macOS

Install the latest stable release:

```bash
curl -fsSL https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/install.sh | sudo bash
```

Select an exact prerelease channel:

```bash
curl -fsSL https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/install.sh | sudo bash -s -- --channel alpha
```

Install an exact published version:

```bash
curl -fsSL https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/install.sh | sudo bash -s -- --version 0.40.0-alpha.1
```

`wget` may be used instead of `curl`:

```bash
wget -qO- https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/install.sh | sudo bash
```

## Versions and channels

The default selection is the latest stable release. Supported named channels are `stable`,
`alpha`, `beta`, and `rc`. Each channel is an exact track: selecting `alpha` does not select a
beta, release candidate, or stable release. Other valid semantic-version prereleases may be
selected with an exact version.

Version and channel selectors are mutually exclusive. Changing channels may intentionally
install a numerically older release. Rerun the installer with the same selection to update
within that track.

## Verify an installation

Run these commands from a new terminal:

```text
musoq --version
musoq manual show install-musoq-cli --no-pager
musoq doctor
```

The version must match the requested release or selected channel. If the command is not found,
open a new terminal so it receives the updated system path, then inspect the installer error
output before repeating the installation.

## Integrity behavior

The installer requires a valid SHA-256 digest for the exact platform asset selected from the
GitHub release. It rejects a missing, malformed, or mismatched digest. A failed download or
verification does not replace the current executable.

The shell installer uses system installation paths and does not edit shell profile files. The
PowerShell installer manages only the system path entry required for the installed executable.

## Remove the Musoq CLI

On Windows, run PowerShell as Administrator:

```powershell
irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1 | iex
```

On Linux or Intel macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/remove.sh | sudo bash
```

Normal removal deletes the system installation and managed path or symlink entries. It preserves
per-user configuration and data. Use purge only when those files should also be removed:

```powershell
$remover = irm https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1
& ([scriptblock]::Create($remover)) -Purge
```

```bash
curl -fsSL https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/bash/remove.sh | sudo bash -s -- --purge
```

Purge is destructive. Review the per-user locations reported by the remover before using it.

## Manual artifacts

Musoq CLI releases may include `Musoq-CLI-Manual-<version>.zip` and its `.sha256` file. The
archive contains the combined Markdown manual, individual chapters, a machine-readable index,
the exact CLI command schema, the supported tool REST schema, and the MCP resource contract.
Check the archive digest before distributing or caching it separately from the release.

## Test installer changes

Run the test suites that apply to the changed scripts:

```powershell
Invoke-Pester ./tests/powershell/Installer.Tests.ps1, ./tests/powershell/Remover.Tests.ps1
```

```bash
bash tests/bash/installer-tests.sh
bash tests/bash/remover-tests.sh
```

The fixtures under `tests/fixtures/` provide deterministic release metadata for selection and
integrity tests. Installer tests must not replace an actual system installation.

## License

See [LICENSE](LICENSE).
