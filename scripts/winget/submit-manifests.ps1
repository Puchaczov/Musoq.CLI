[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $ManifestDirectory
)

$ErrorActionPreference = 'Stop'
if (-not $env:WINGET_CREATE_GITHUB_TOKEN) { throw 'Set the WINGET_CREATE_GITHUB_TOKEN Actions secret' }

$exe = Join-Path $env:RUNNER_TEMP 'wingetcreate.exe'
$url = 'https://github.com/microsoft/winget-create/releases/download/v1.28.1.0/wingetcreate.exe'
Invoke-WebRequest -Uri $url -OutFile $exe
if ((Get-FileHash -LiteralPath $exe).Hash -ne '63d980ba79e97042395bd6eb5992c2db9e01e9e7a8a22958a95c288f27310413') {
    throw 'WinGetCreate SHA-256 did not match'
}

& $exe submit --no-open $ManifestDirectory
if ($LASTEXITCODE -ne 0) { throw "WinGetCreate submission failed ($LASTEXITCODE)" }
