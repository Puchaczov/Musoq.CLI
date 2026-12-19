# Test installer changes

Run the suites for the scripts you changed from the repository root. The tests use
fixtures and temporary directories to check release selection, archive integrity,
installation and removal.

## Windows

```powershell
.\tests\powershell\Installer.Tests.ps1
.\tests\powershell\Remover.Tests.ps1
```

## Linux

```bash
bash tests/bash/installer-tests.sh
bash tests/bash/remover-tests.sh
```

## Installed CLI checks

Run these opt-in checks before shipping changes to installation, archive layout,
launcher routing or server startup. Use trusted, digest-verified x64 ZIPs for the
same platform. Supply a paired candidate and the original managed 0.40.5 release.
Record the two repository revisions, hashes and output alongside your development
evidence. The normal installer CI continues to use the fast fixture suites.

Use a fresh PowerShell 7 process on Windows with Python 3 on PATH. The test
substitutes local downloads and machine PATH updates, and directs Program Files
to a unique directory under `.artifacts/`.

```powershell
pwsh -NoProfile -File tests/powershell/InstalledCli.ps1 -Candidate $candidate -Legacy $legacy
```

On Ubuntu and Alpine x64, run as root in a disposable container with Bash,
Python 3, jq, unzip, SHA-256 tools and Musoq runtime prerequisites. Mount the
repository and archives read-only. The test substitutes local downloads, skips
package installation and directs the installation and symlinks to a temporary tree.

```bash
bash tests/bash/installed-cli.sh "$candidate" "$legacy"
```

These checks use the installer transaction for each transition, even if a local
candidate still carries the legacy version number. They exercise the ordinary
version selector for healthy reuse and repair. Each installation gets isolated
state and an ephemeral HTTP port. The probe checks the version, help, a managed
command, cold and warm SQL, server identity, explicit startup, shutdown and
removal while running. Keep failed Windows fixtures for diagnosis.

### Additional package checks

With Node.js 22.14 or newer, npm 11 and Python 3.11 or newer, run
`python -B tests/installed-npm.py "$candidate"` on each x64 target. It builds
temporary platform and launcher tarballs, installs them offline and runs the
existing npm runtime probe, including Ctrl+C and failure exit status.

Run `python -B -m unittest discover -s tests/winget` with the WinGet requirements
installed. Validate generated manifests with `winget validate --manifest` and the
manifest directory. Use the existing WinGet install workflow only on a clean
Windows runner without Musoq on PATH. That workflow changes WinGet settings and
installs the published package. Manifest validation alone does not test installation.
