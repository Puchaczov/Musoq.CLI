$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$requiredVersion = [version]'1.29.380'
$windowsApps = Join-Path $env:LOCALAPPDATA 'Microsoft/WindowsApps'
$env:Path = "$windowsApps;$env:Path"

function Get-WinGetVersion {
    if (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue) {
        return [version]((winget.exe --version).TrimStart('v'))
    }
    return [version]'0.0'
}

if ((Get-WinGetVersion) -lt $requiredVersion) {
    Install-Module -Name Microsoft.WinGet.Client -RequiredVersion $requiredVersion -Repository PSGallery -Scope CurrentUser -Force
    Repair-WinGetPackageManager -Version $requiredVersion.ToString() -Force
}

$installedVersion = Get-WinGetVersion
if ($installedVersion -lt $requiredVersion) {
    throw "WinGet $installedVersion is older than the required $requiredVersion"
}
Write-Output "WinGet $installedVersion"
$windowsApps | Out-File -FilePath $env:GITHUB_PATH -Encoding utf8 -Append
