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
