[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $ManifestDirectory,

    [Parameter(Mandatory)]
    [string] $Version
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$runnerPath = $env:Path
function Update-MusoqTestPath {
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$runnerPath;$machinePath;$userPath"
}

Update-MusoqTestPath
if (Get-Command Musoq.exe -CommandType Application -ErrorAction SilentlyContinue) {
    throw 'Musoq was already available before the WinGet installation'
}

winget.exe validate --manifest $ManifestDirectory --disable-interactivity
winget.exe settings --enable LocalManifestFiles
winget.exe install --manifest $ManifestDirectory --scope user --accept-source-agreements --accept-package-agreements --disable-interactivity
$musoq = $null
try {
    Update-MusoqTestPath
    $musoq = (Get-Command Musoq.exe -CommandType Application).Source
    $versionOutput = @(& $musoq --version)
    $versionOutput | Write-Output
    if ($versionOutput[0] -cne "musoq $Version") {
        throw "Expected Musoq $Version"
    }

    # A running server can satisfy a direct query without exercising the installed host.
    & $musoq skills --help | Out-Null
    $json = & $musoq run 'SELECT 1 AS Value FROM system.dual()' --hint sql --format json
    $json | Write-Output
    $rows = ($json -join "`n") | ConvertFrom-Json -NoEnumerate
    if ($rows -isnot [array] -or $rows.Count -ne 1 -or $rows[0].Value -ne 1) {
        throw 'Expected one SQL result row with Value equal to 1'
    }
} finally {
    try {
        if ($musoq) { & $musoq quit --wait 20 }
    } finally {
        winget.exe uninstall --manifest $ManifestDirectory --scope user --accept-source-agreements --disable-interactivity
    }
}

Update-MusoqTestPath
if ((Test-Path -LiteralPath $musoq) -or (Get-Command Musoq.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Musoq was still available after WinGet uninstall'
}
