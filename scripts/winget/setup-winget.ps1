$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$windowsApps = Join-Path $env:LOCALAPPDATA 'Microsoft/WindowsApps'
$env:Path += ";$windowsApps"
if (-not (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    Install-Module -Name Microsoft.WinGet.Client -RequiredVersion '1.29.380' -Repository PSGallery -Scope CurrentUser -Force
    Repair-WinGetPackageManager -Version '1.29.380' -Force
}
winget.exe --version
$windowsApps | Out-File -FilePath $env:GITHUB_PATH -Encoding utf8 -Append
