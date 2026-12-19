[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Candidate,
    [Parameter(Mandatory)][string]$Legacy
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $PSVersionTable.PSVersion.Major -lt 7) { throw 'Use PowerShell 7 on Windows.' }
$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$work = Join-Path "$repo/.artifacts" ("installed-" + [guid]::NewGuid().ToString('N'))
$directory = Join-Path $work 'Musoq'
$original = $env:ProgramFiles
$env:MUSOQ_INSTALLER_SOURCE_ONLY = '1'
$env:MUSOQ_REMOVER_SOURCE_ONLY = '1'
. "$repo/scripts/powershell/install.ps1"

# Substitute only external I/O, elevation and machine-wide PATH updates.
function Test-IsAdministrator { return $true }
function Set-MachinePathState {}
function Restore-MachinePathState {}
function Get-ReleaseByVersion { return $script:fixture }
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing)
    Copy-Item -LiteralPath $Uri -Destination $OutFile
}

function Install-Fixture([string]$Archive, [string]$Tag) {
    $file = Get-Item -LiteralPath $Archive
    $script:fixture = @{
        tag_name = $Tag
        assets = @(@{
            name = 'Musoq-win-x64.zip'
            size = $file.Length
            digest = "sha256:$((Get-FileHash -LiteralPath $file.FullName).Hash)"
            browser_download_url = $file.FullName
        })
    }
    Install-MusoqRelease $script:fixture
    if (Test-MusoqRunning $directory) { throw 'Previous server survived replacement.' }
}

function Test-InstalledRuntime($Tag, $State) {
    python "$repo/tests/installed-runtime.py" $directory $Tag $State
    if ($LASTEXITCODE) { throw 'Runtime verification failed.' }
    if ($State -eq 'stopped') {
        # The HTTP shutdown acknowledgement can precede release of the executable.
        $deadline = [DateTime]::UtcNow.AddSeconds(20)
        while (Test-MusoqRunning $directory) {
            if ([DateTime]::UtcNow -ge $deadline) { throw 'Server survived quit.' }
            Start-Sleep -Milliseconds 100
        }
    }
}

$zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Candidate).Path)
try {
    $reader = [IO.StreamReader]::new($zip.GetEntry('musoq.pair.json').Open())
    try { $tag = ($reader.ReadToEnd() | ConvertFrom-Json).version } finally { $reader.Dispose() }
}
finally { $zip.Dispose() }

New-Item -ItemType Directory -Path $work | Out-Null
try {
    $env:ProgramFiles = $work
    Install-Fixture $Legacy '0.40.5'
    Test-InstalledRuntime '0.40.5' running
    Install-Fixture $Candidate $tag
    Test-InstalledRuntime $tag stopped
    New-Item -ItemType File -Path "$directory/healthy" | Out-Null
    Invoke-MusoqInstaller -Version $tag
    if (!(Test-Path "$directory/healthy")) { throw 'Replaced healthy installation.' }
    Remove-Item -LiteralPath "$directory/Musoq.Host.exe"
    Invoke-MusoqInstaller -Version $tag
    if (Test-Path "$directory/healthy") { throw 'Repair skipped.' }
    Test-InstalledRuntime $tag running
    Install-Fixture $Legacy '0.40.5'
    if (Test-Path "$directory/Musoq.Host.exe") { throw 'Stale companion.' }
    Test-InstalledRuntime '0.40.5' stopped
    Install-Fixture $Candidate $tag
    Test-InstalledRuntime $tag running

    . "$repo/scripts/powershell/remove.ps1"
    function Test-IsAdministrator { return $true }
    function Remove-MachinePathEntry {}
    Invoke-MusoqRemover -InstallDirectory $directory
    if ((Test-Path $directory) -or (Test-MusoqRunning $directory)) { throw 'Incomplete removal.' }
    Remove-Item -LiteralPath $work
    Write-Host 'PASS installed PowerShell lifecycle'
}
finally {
    $env:ProgramFiles = $original
    if (Test-Path -LiteralPath "$directory/musoq.bootstrap.json") { Stop-Musoq $directory }
}
