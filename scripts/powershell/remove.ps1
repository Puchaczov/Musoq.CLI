param(
    [switch]$Debug,
    [switch]$Purge,
    [string]$OriginalUserProfile,
    [string]$OriginalAppData,
    [string]$OriginalLocalAppData,
    [string]$OriginalTemporaryDirectory
)

$script:RemoverUrl = 'https://raw.githubusercontent.com/Puchaczov/Musoq.CLI/refs/heads/main/scripts/powershell/remove.ps1'

function Throw-RemoverError {
    param([Parameter(Mandatory)][string]$Message)
    throw [System.InvalidOperationException]::new($Message)
}

function Get-RemovalElevationArguments {
    param(
        [string]$ScriptPath,
        [bool]$DebugEnabled,
        [bool]$PurgeEnabled,
        [string]$UserProfile,
        [string]$AppData,
        [string]$LocalAppData,
        [string]$TemporaryDirectory
    )

    $arguments = @()
    if ($DebugEnabled) { $arguments += '-Debug' }
    if ($PurgeEnabled) { $arguments += '-Purge' }
    $caller = [ordered]@{
        OriginalUserProfile = $UserProfile
        OriginalAppData = $AppData
        OriginalLocalAppData = $LocalAppData
        OriginalTemporaryDirectory = $TemporaryDirectory
    }

    if ($ScriptPath) {
        foreach ($key in $caller.Keys) {
            $value = $caller[$key]
            if ($value) {
                if ($value.Contains('"')) { Throw-RemoverError 'Invalid caller directory.' }
                $arguments += @("-$key", ('"{0}"' -f ($value -replace '(\\+)$', '$1$1')))
            }
        }
        return @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $ScriptPath)) + $arguments
    }

    $invocation = "`$content = Invoke-RestMethod -Uri '$($script:RemoverUrl)'; & ([scriptblock]::Create(`$content))"
    if ($DebugEnabled) { $invocation += ' -Debug' }
    if ($PurgeEnabled) { $invocation += ' -Purge' }
    foreach ($key in $caller.Keys) {
        if ($caller[$key]) { $invocation += " -$key '$($caller[$key].Replace("'", "''"))'" }
    }
    $bytes = [Text.Encoding]::Unicode.GetBytes($invocation)
    return @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', [Convert]::ToBase64String($bytes))
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Restart-RemoverElevated {
    param([bool]$DebugEnabled, [bool]$PurgeEnabled, [string]$UserProfile, [string]$AppData, [string]$LocalAppData, [string]$TemporaryDirectory)
    $arguments = Get-RemovalElevationArguments -ScriptPath $PSCommandPath @PSBoundParameters
    $process = Start-Process powershell.exe -ArgumentList $arguments -Verb RunAs -PassThru -Wait -ErrorAction Stop
    if ($process.ExitCode -ne 0) {
        Throw-RemoverError "The elevated remover failed with exit code $($process.ExitCode)."
    }
}

function Test-MusoqRunning {
    param([string]$Path)

    $paths = @((Join-Path $Path 'Musoq.exe'), (Join-Path $Path 'Musoq.Host.exe'))
    foreach ($process in @(Get-Process -Name Musoq,Musoq.Host -ErrorAction SilentlyContinue)) {
        if ($paths -contains $process.Path) { return $true }
        if (!$process.Path -and !$process.HasExited) { throw "Cannot verify Musoq process $($process.Id)." }
    }
    return $false
}

function Stop-Musoq {
    param([Parameter(Mandatory)][string]$Path)

    if (!(Test-MusoqRunning $Path)) { return }
    $executablePath = Join-Path $Path 'Musoq.exe'
    Write-Host 'Stopping running Musoq instance...'
    $deadline = [DateTime]::UtcNow.AddSeconds(20)
    if (Test-Path -LiteralPath $executablePath -PathType Leaf) {
        $request = Start-Process -FilePath $executablePath -ArgumentList 'quit' -WindowStyle Hidden -PassThru -ErrorAction Stop
        try {
            if (!$request.WaitForExit(20000)) {
                $request.Kill()
                throw 'Musoq quit timed out.'
            }
        }
        finally { $request.Dispose() }
    }
    do {
        if (!(Test-MusoqRunning $Path)) { return }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)

    Throw-RemoverError 'Musoq did not stop within 20 seconds.'
}

function Remove-MachinePathEntry {
    param([Parameter(Mandatory)][string]$InstallDirectory)

    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $segments = @($machinePath -split ';' | Where-Object { $_ -and $_ -cne $InstallDirectory })
    $updatedPath = $segments -join ';'
    if ($updatedPath -cne $machinePath) {
        [Environment]::SetEnvironmentVariable('Path', $updatedPath, 'Machine')
    }
    $env:Path = (@($env:Path -split ';' | Where-Object { $_ -and $_ -cne $InstallDirectory }) -join ';')
}

function Get-UserDataPaths {
    param([string]$UserProfile, [string]$AppData)

    $paths = @()
    if ($AppData) { $paths += Join-Path $AppData 'Musoq' }
    if ($UserProfile) { $paths += Join-Path $UserProfile '.musoq' }
    return $paths
}

function Remove-UserData {
    param([Parameter(Mandatory)][string[]]$Paths)
    foreach ($path in $Paths) {
        if (Test-Path -LiteralPath $path) {
            if ((Split-Path $path -Leaf) -notin 'Musoq','.musoq' -or !(Test-MusoqPlainPath $path)) {
                Throw-RemoverError "Refusing unexpected user data path $path"
            }
            Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
            Write-Host "Removed user data $path"
        }
    }
}

function Test-MusoqPlainPath([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:[\\/]' -or $Path -match '(^|[\\/])\.\.?([\\/]|$)') { return $false }
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) { return $false }
        $current = [IO.Path]::GetDirectoryName($current)
    }
    return $true
}

function Read-MusoqMarker([string]$Path) {
    if (![IO.File]::Exists($Path) -or !(Test-MusoqPlainPath $Path)) { return }
    $content = [IO.File]::ReadAllText($Path)
    try { return ($content | ConvertFrom-Json -ErrorAction Stop) }
    catch { return }
}

function Get-MusoqChildren([string]$Path) {
    if (![IO.Directory]::Exists($Path)) { return }
    if (!(Test-MusoqPlainPath $Path)) { Write-Warning "Retained redirected directory $Path"; return }
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Write-Warning "Retained redirect $($item.FullName)"
        } else { $item }
    }
}

function Remove-MusoqOwnedFile([string]$Root, [string]$Path) {
    $prefix = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $file = [IO.Path]::GetFullPath($Path)
    if (!$file.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or !(Test-MusoqPlainPath $file)) {
        Throw-RemoverError "Refusing unexpected path $Path"
    }
    [IO.File]::Delete($file)
    Write-Host "Removed Musoq file $file"
}

function Remove-MusoqCompiledCache([string]$Root) {
    if (![IO.Directory]::Exists($Root)) { return }
    if (!(Test-MusoqPlainPath $Root)) { Write-Warning "Retained redirected cache $Root"; return }
    $manifest = Join-Path $Root '.musoq-compiled-query-cache-owner.json'
    $owner = Read-MusoqMarker $manifest
    if ($owner.manifestSchemaVersion -ne 1 -or !$owner.runtimePackageSignature) {
        Write-Warning "Retained unverified cache $Root"
        return
    }
    $lock = Join-Path (Split-Path $Root -Parent) '.CompiledQueries.lock'
    $lease = $null
    if ([IO.File]::Exists($lock)) {
        if (!(Test-MusoqPlainPath $lock)) { Write-Warning "Retained redirected lock $lock"; return }
        $lease = [IO.File]::Open($lock,'Open','Read','None')
    }
    try {
        foreach ($entry in Get-MusoqChildren $Root) {
            if ($entry.FullName -eq $manifest) { continue }
            if (!$entry.PSIsContainer -or $entry.Name -notmatch '^query_[0-9a-f]{64}$') {
                Write-Warning "Retained unknown entry $($entry.FullName)"
                continue
            }
            $metadata = Read-MusoqMarker (Join-Path $entry.FullName 'artifact.json')
            if (!$metadata.schemaVersion -or !$metadata.runnableTypeName) {
                Write-Warning "Retained unverified compilation $($entry.FullName)"
                continue
            }
            foreach ($item in Get-MusoqChildren $entry.FullName | Sort-Object { $_.Name -eq 'artifact.json' }) {
                if (!$item.PSIsContainer -and $item.Name -in 'artifact.dll','artifact.pdb','artifact.json') {
                    Remove-MusoqOwnedFile $Root $item.FullName
                } else { Write-Warning "Retained unknown file $($item.FullName)" }
            }
        }
        Remove-MusoqOwnedFile $Root $manifest
    }
    finally { if ($lease) { $lease.Dispose() } }
}

function Remove-MusoqShadows([string]$Root) {
    foreach ($version in Get-MusoqChildren $Root) {
        if (!$version.PSIsContainer) { Write-Warning "Retained $($version.FullName)"; continue }
        foreach ($folder in Get-MusoqChildren $version.FullName) {
            $marker = Join-Path $folder.FullName '.musoq-shadow-owner.json'
            $owner = Read-MusoqMarker $marker
            if ($owner.ManifestSchemaVersion -ne 1 -or !$owner.PluginName -or
                $folder.Name -notmatch ('^' + [regex]::Escape($owner.PluginName) + '(_\d+)?$') -or
                $version.Name -notin @($owner.PackageVersion,$owner.AssemblyVersion) -or
                !($owner.AssemblyVersion -as [version])) {
                Write-Warning "Retained unverified shadow $($folder.FullName)"
                continue
            }
            $pending = New-Object System.Collections.Stack
            $pending.Push($folder.FullName)
            while ($pending.Count) {
                foreach ($item in Get-MusoqChildren $pending.Pop()) {
                    if ($item.FullName -eq $marker) { continue }
                    $relative = $item.FullName.Substring($folder.FullName.Length + 1)
                    if ($item.PSIsContainer) {
                        if ($owner.Files) { $pending.Push($item.FullName) }
                        else { Write-Warning "Retained $($item.FullName)" }
                    } elseif ($relative -in $owner.Files -or (!$owner.Files -and $relative -eq "$($owner.PluginName).dll")) {
                        Remove-MusoqOwnedFile $Root $item.FullName
                    } else { Write-Warning "Retained $($item.FullName)" }
                }
            }
            Remove-MusoqOwnedFile $Root $marker
        }
    }
}

function Remove-MusoqDownloads([string]$Root) {
    foreach ($item in Get-MusoqChildren $Root) {
        if ($item.Name -notin 'artifacts','extracted') { Write-Warning "Retained local or unknown download $($item.FullName)" }
    }
    foreach ($archive in Get-MusoqChildren (Join-Path $Root 'artifacts')) {
        if ($archive.PSIsContainer -or $archive.Name -notmatch '^[0-9a-f]{64}\.zip$' -or
            (Get-FileHash -LiteralPath $archive.FullName -Algorithm SHA256 -ErrorAction Stop).Hash -ne $archive.BaseName) {
            Write-Warning "Retained unverified archive $($archive.FullName)"
            continue
        }
        $folder = Join-Path $Root "extracted\$($archive.BaseName)"
        if ([IO.Directory]::Exists($folder) -and (Test-MusoqPlainPath $folder)) {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $zip = [IO.Compression.ZipFile]::OpenRead($archive.FullName)
            try {
                $names = @($zip.Entries | ForEach-Object { $_.FullName.Replace('/','\') })
                $pending = New-Object System.Collections.Stack
                $pending.Push($folder)
                while ($pending.Count) {
                    foreach ($item in Get-MusoqChildren $pending.Pop()) {
                        if ($item.PSIsContainer) { $pending.Push($item.FullName) }
                        elseif ($item.FullName.Substring($folder.Length + 1) -cin $names) {
                            Remove-MusoqOwnedFile $Root $item.FullName
                        } else { Write-Warning "Retained $($item.FullName)" }
                    }
                }
            } finally { $zip.Dispose() }
        }
        Remove-MusoqOwnedFile $Root $archive.FullName
    }
}

function Remove-MusoqLocalFiles([string]$Root) {
    foreach ($item in Get-MusoqChildren (Join-Path $Root 'Cache')) {
        if ($item.Name -notin 'Registry','CompiledQueries','Documentation','DataSources') {
            Write-Warning "Retained $($item.FullName)"
        }
    }
    foreach ($item in Get-MusoqChildren $Root) {
        if ($item.PSIsContainer -and $item.Name -in 'Logs','Cache') { continue }
        if (!$item.PSIsContainer -and $item.Name -match '^appsettings(\.(Production|Development|Staging|QA|homelab|local))?\.json$') {
            Remove-MusoqOwnedFile $Root $item.FullName
        } else { Write-Warning "Retained $($item.FullName)" }
    }
    foreach ($item in Get-MusoqChildren (Join-Path $Root 'Logs')) {
        if ($item.PSIsContainer -and $item.Name -eq 'LogInference') { continue }
        if (!$item.PSIsContainer -and $item.Name -match '^\{Date\}\d{8}(_\d+)?\.log$') {
            Remove-MusoqOwnedFile $Root $item.FullName
        } else { Write-Warning "Retained $($item.FullName)" }
    }
    foreach ($item in Get-MusoqChildren (Join-Path $Root 'Logs\LogInference')) {
        if (!$item.PSIsContainer -and $item.Name -match '^log-inference-\d{8}-\d{9}-[a-f0-9]{32}\.json$') {
            Remove-MusoqOwnedFile $Root $item.FullName
        } else { Write-Warning "Retained $($item.FullName)" }
    }
    foreach ($item in Get-MusoqChildren (Join-Path $Root 'Cache\Registry')) {
        if ($item.Name -match '^plugin-registry(-[a-f0-9]{64})?\.json$') {
            $registry = Read-MusoqMarker $item.FullName
            if ($registry.schemaVersion -and $registry.lastUpdated -and $null -ne $registry.plugins) {
                Remove-MusoqOwnedFile $Root $item.FullName
                continue
            }
        }
        Write-Warning "Retained $($item.FullName)"
    }
    foreach ($edition in Get-MusoqChildren (Join-Path $Root 'Cache\Documentation')) {
        foreach ($folder in Get-MusoqChildren $edition.FullName) {
            if ($folder.Name -notmatch '^[a-f0-9]{64}$') { Write-Warning "Retained $($folder.FullName)"; continue }
            foreach ($item in Get-MusoqChildren $folder.FullName) {
                if (!$item.PSIsContainer -and $item.Name -in 'index.html','tokens.css','documentation.css','documentation.js') {
                    Remove-MusoqOwnedFile $Root $item.FullName
                } else { Write-Warning "Retained $($item.FullName)" }
            }
        }
    }
}

function Remove-AdditionalMusoqData([string]$LocalAppData, [string]$TemporaryDirectory) {
    $failed = $false
    $tasks = @()
    if ($LocalAppData) {
        $root = Join-Path $LocalAppData 'Musoq'
        $tasks += { Remove-MusoqLocalFiles $root }
        $tasks += { Remove-MusoqCompiledCache (Join-Path $root 'Cache\CompiledQueries') }
        $tasks += { Remove-MusoqShadows (Join-Path $root 'Cache\DataSources\ShadowCopies') }
        $tasks += { Remove-MusoqDownloads (Join-Path $root 'Cache\DataSources\Downloads') }
    }
    if ($TemporaryDirectory) {
        $tasks += { Remove-MusoqCompiledCache (Join-Path $TemporaryDirectory 'Server\Cache\CompiledQueries') }
        $tasks += { Remove-MusoqShadows (Join-Path $TemporaryDirectory 'Server\DataSources') }
    }
    foreach ($task in $tasks) {
        try { & $task }
        catch { $failed = $true; Write-Warning $_.Exception.Message }
    }
    return $failed
}

function Invoke-MusoqRemover {
    param(
        [bool]$DebugEnabled,
        [bool]$PurgeEnabled,
        [string]$UserProfile,
        [string]$AppData,
        [string]$InstallDirectory = (Join-Path $env:ProgramFiles 'Musoq'),
        [string]$LocalAppData,
        [string]$TemporaryDirectory
    )

    $DebugPreference = if ($DebugEnabled) { 'Continue' } else { 'SilentlyContinue' }
    $callerProfile = if ($UserProfile) { $UserProfile } else { $env:USERPROFILE }
    $callerAppData = if ($AppData) { $AppData } else { $env:APPDATA }
    $callerLocal = if ($LocalAppData) { $LocalAppData } elseif (!$UserProfile) { $env:LOCALAPPDATA }
    $callerTemp = if ($TemporaryDirectory) { $TemporaryDirectory } elseif (!$UserProfile) { [IO.Path]::GetTempPath() }
    if (-not (Test-IsAdministrator)) {
        Write-Host 'Relaunching the Musoq remover with elevated rights...'
        Restart-RemoverElevated -DebugEnabled $DebugEnabled -PurgeEnabled $PurgeEnabled -UserProfile $callerProfile -AppData $callerAppData -LocalAppData $callerLocal -TemporaryDirectory $callerTemp
        return
    }

    if (Test-Path -LiteralPath $InstallDirectory) {
        if ((Split-Path $InstallDirectory -Leaf) -ne 'Musoq' -or !(Test-MusoqPlainPath $InstallDirectory)) {
            Throw-RemoverError "Refusing unexpected installation path $InstallDirectory"
        }
        Stop-Musoq $InstallDirectory
        Remove-Item -LiteralPath $InstallDirectory -Recurse -Force -ErrorAction Stop
        Write-Host "Removed installation directory $InstallDirectory"
    }
    else {
        Write-Host "Installation directory $InstallDirectory does not exist."
    }

    Remove-MachinePathEntry $InstallDirectory
    if ($PurgeEnabled) {
        $incomplete = Remove-AdditionalMusoqData $callerLocal $callerTemp
        Remove-UserData (Get-UserDataPaths -UserProfile $callerProfile -AppData $callerAppData)
        if ($incomplete) { Throw-RemoverError 'Some Musoq files could not be removed. Review the warnings and retry.' }
    }
    Write-Host 'Musoq removal completed.'
}

if ($env:MUSOQ_REMOVER_SOURCE_ONLY -ne '1') {
    try {
        Invoke-MusoqRemover -DebugEnabled ([bool]$Debug) -PurgeEnabled ([bool]$Purge) -UserProfile $OriginalUserProfile -AppData $OriginalAppData -LocalAppData $OriginalLocalAppData -TemporaryDirectory $OriginalTemporaryDirectory
    }
    catch {
        throw
    }
}
