$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$env:MUSOQ_REMOVER_SOURCE_ONLY = '1'
. (Join-Path $repoRoot 'scripts\powershell\remove.ps1')
$script:Tests = 0

function Assert-Equal($Expected, $Actual, [string]$Message) {
    $script:Tests++
    if ($Expected -cne $Actual) { throw "FAIL: $Message (expected '$Expected', got '$Actual')" }
}

function Assert-Throws([scriptblock]$Action, [string]$Message) {
    $script:Tests++
    try { & $Action; throw "FAIL: $Message" } catch {
        if ($_.Exception.Message -eq "FAIL: $Message") { throw }
    }
}

$memoryArguments = Get-RemovalElevationArguments -ScriptPath $null -DebugEnabled $true -PurgeEnabled $true -UserProfile 'C:\Users\Musoq User' -AppData 'C:\Users\Musoq User\AppData\Roaming'
Assert-Equal $true ($memoryArguments -contains '-EncodedCommand') 'in-memory elevation uses encoded command'
$encodedCommand = $memoryArguments[$memoryArguments.IndexOf('-EncodedCommand') + 1]
$decodedCommand = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encodedCommand))
Assert-Equal $true ($decodedCommand.Contains('-Debug -Purge')) 'in-memory elevation preserves switches'
Assert-Equal $true ($decodedCommand.Contains("-OriginalUserProfile 'C:\Users\Musoq User'")) 'in-memory elevation preserves original user profile'
Assert-Equal $true ($decodedCommand.Contains("-OriginalAppData 'C:\Users\Musoq User\AppData\Roaming'")) 'in-memory elevation preserves original app data'

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('MusoqRemoverTests.' + [guid]::NewGuid().ToString('N'))
try {
    $userProfile = Join-Path $testRoot 'profile'
    $appData = Join-Path $testRoot 'appdata'
    $paths = @(Get-UserDataPaths -UserProfile $userProfile -AppData $appData)
    Assert-Equal (Join-Path $appData 'Musoq') $paths[0] 'app data path is included in purge'
    Assert-Equal (Join-Path $userProfile '.musoq') $paths[1] 'plugin path is included in purge'

    foreach ($path in $paths) { New-Item -Path $path -ItemType Directory -Force | Out-Null }
    Remove-UserData $paths
    Assert-Equal $false (Test-Path -LiteralPath $paths[0]) 'purge removes app data'
    Assert-Equal $false (Test-Path -LiteralPath $paths[1]) 'purge removes plugin data'

    $local = Join-Path $testRoot "User's local"
    $temp = Join-Path $testRoot "User's temp"
    $fileArgs = Get-RemovalElevationArguments -ScriptPath 'C:\test folder\remove.ps1' -LocalAppData $local -TemporaryDirectory $temp
    Assert-Equal $true ($fileArgs -contains ('"{0}"' -f $local)) 'file elevation quotes local app data'
    Assert-Equal $true ($fileArgs -contains ('"{0}"' -f $temp)) 'file elevation quotes temporary directory'
    $memory = Get-RemovalElevationArguments -LocalAppData $local -TemporaryDirectory $temp
    $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($memory[-1]))
    Assert-Equal $true ($decoded.Contains($local.Replace("'","''")) -and $decoded.Contains($temp.Replace("'","''"))) 'memory elevation escapes caller paths'
    function New-TestFile([string]$Base, [string]$Relative, [string]$Text = 'test') {
        $file = Join-Path $Base $Relative
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file)) | Out-Null
        [IO.File]::WriteAllText($file, $Text)
        return $file
    }
    function Test-IsAdministrator { return $true }
    function Remove-MachinePathEntry { }
    function Stop-Musoq { throw 'Unexpected installation' }
    $options = @{UserProfile=$userProfile; AppData=$appData; LocalAppData=$local; TemporaryDirectory=$temp; InstallDirectory=(Join-Path $testRoot 'missing')}
    $settings = New-TestFile $local 'Musoq\appsettings.Production.json' '{}'
    $log = New-TestFile $local 'Musoq\Logs\{Date}20261215.log'
    $trace = New-TestFile $local 'Musoq\Logs\LogInference\log-inference-20261215-122300001-12345678901234567890123456789012.json'
    $registry = New-TestFile $local 'Musoq\Cache\Registry\plugin-registry.json' '{"schemaVersion":"1.0","plugins":[],"lastUpdated":"2026-01-01"}'
    $owner = New-TestFile $temp 'Server\Cache\CompiledQueries\.musoq-compiled-query-cache-owner.json' '{"manifestSchemaVersion":1,"runtimePackageSignature":"fixture"}'
    $entry = 'Server\Cache\CompiledQueries\query_' + ('a' * 64)
    $dll = New-TestFile $temp "$entry\artifact.dll"
    $metadata = New-TestFile $temp "$entry\artifact.json" '{"schemaVersion":1,"runnableTypeName":"Query"}'
    $shadow = New-TestFile $temp 'Server\DataSources\1.0.0\Example\.musoq-shadow-owner.json' '{"ManifestSchemaVersion":1,"PluginName":"Example","PackageVersion":"1.0.0","AssemblyVersion":"1.0.0.0"}'
    $plugin = New-TestFile $temp 'Server\DataSources\1.0.0\Example\Example.dll'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $source = New-TestFile $testRoot 'source\Plugin.zip'
    $archive = Join-Path $testRoot 'package.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory((Split-Path $source -Parent), $archive)
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    $downloads = Join-Path $local 'Musoq\Cache\DataSources\Downloads'
    $zip = New-TestFile $downloads "artifacts\$hash.zip"
    [IO.File]::Copy($archive, $zip, $true)
    $extracted = New-TestFile $downloads "extracted\$hash\Plugin.zip"
    $newShadow = New-TestFile $local 'Musoq\Cache\DataSources\ShadowCopies\1.0.0\Example\.musoq-shadow-owner.json' '{"ManifestSchemaVersion":1,"PluginName":"Example","PackageVersion":"1.0.0","AssemblyVersion":"1.0.0.0","Files":["sub\\fixture.dll"]}'
    $newPlugin = New-TestFile $local 'Musoq\Cache\DataSources\ShadowCopies\1.0.0\Example\sub\fixture.dll'
    $keep = @(
        New-TestFile $downloads "extracted\$hash\user.txt"
        New-TestFile $downloads "local-artifacts\$hash.zip"
        New-TestFile $downloads ('artifacts\' + ('f' * 64) + '.zip')
        New-TestFile $local 'Musoq\unknown.txt'
        New-TestFile $local 'Musoq\Logs\my.log'
        New-TestFile $local 'Musoq\Cache\Registry\plugin-registry-other.json'
        New-TestFile $temp 'Server\Cache\CompiledQueries\my\artifact.dll'
        New-TestFile $temp 'Server\DataSources\1.0.0\Example\notes.txt'
        New-TestFile $temp 'Server\other\appsettings.json'
        New-TestFile $local 'MusoqOther\appsettings.json'
        New-TestFile $testRoot 'custom\Logs\{Date}20261215.log'
        New-TestFile $testRoot 'installation\cache\Registry\plugin-registry.json'
    )
    $junction = Join-Path $local 'Musoq\Cache\Documentation'
    New-Item -ItemType Junction -Path $junction -Target (Join-Path $testRoot 'custom') | Out-Null
    try {
        Invoke-MusoqRemover @options
        Assert-Equal $true (Test-Path -LiteralPath $settings) 'normal removal preserves settings'
        $stream = [IO.File]::Open($log,'Open','Read','None')
        try { Assert-Throws { Invoke-MusoqRemover @options -PurgeEnabled $true } 'locked log signals incomplete purge' }
        finally { $stream.Dispose() }
        Invoke-MusoqRemover @options -PurgeEnabled $true
        Invoke-MusoqRemover @options -PurgeEnabled $true
        foreach ($path in @($settings,$log,$trace,$registry,$owner,$dll,$metadata,$plugin,$shadow,$zip,$extracted,$newShadow,$newPlugin)) {
            Assert-Equal $false (Test-Path -LiteralPath $path) "removed owned file $path"
        }
        foreach ($path in $keep + @($junction)) { Assert-Equal $true (Test-Path -LiteralPath $path) "retained $path" }
    }
    finally { [IO.Directory]::Delete($junction) }
}
finally { Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue }

$removerSource = Get-Content (Join-Path $repoRoot 'scripts\powershell\remove.ps1') -Raw
Assert-Equal $false ($removerSource -match '\bRead-Host\b') 'remover does not pause the caller shell'
Assert-Equal $false ($removerSource -match '(?m)^\s*exit(?:\s|$)') 'remover does not exit the caller shell'
Assert-Throws { Throw-RemoverError 'test error' } 'remover errors are throwable'

& {
    function Get-Process {
        param($Name)
        if ($Name -contains 'Musoq.Host') { [pscustomobject]@{ Path = 'C:\Owned\Musoq.Host.exe' } }
    }
    Assert-Equal $true (Test-MusoqRunning 'C:\owned') 'companion detected without launcher'
    Assert-Equal $false (Test-MusoqRunning 'C:\other') 'unrelated installation ignored'
}

Write-Host "PASS: $($script:Tests) PowerShell remover assertions"
