# Installs a built Talestow into %LOCALAPPDATA%\Programs\Talestow and adds
# Desktop and Start menu shortcuts.
#   powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1 [-Source <folder>]
param(
    [string]$Source = (Join-Path $PSScriptRoot '..\build\windows\x64\runner\Release')
)
$ErrorActionPreference = 'Stop'

$Source = (Resolve-Path $Source).Path
if (-not (Test-Path (Join-Path $Source 'talestow.exe'))) {
    throw "talestow.exe not found in $Source. Build first: flutter build windows --release"
}

$dest = Join-Path $env:LOCALAPPDATA 'Programs\Talestow'
$exe = Join-Path $dest 'talestow.exe'

$running = Get-Process talestow -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -eq $exe }
if ($running) {
    throw 'Talestow is running from the install folder. Close it and run this again.'
}

New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $Source '*') $dest -Recurse -Force
Write-Host "Installed to $dest"

$shell = New-Object -ComObject WScript.Shell
$places = @(
    [Environment]::GetFolderPath('Desktop'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) '')
)
foreach ($dir in $places) {
    $lnk = $shell.CreateShortcut((Join-Path $dir 'Talestow.lnk'))
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $dest
    $lnk.IconLocation = "$exe,0"
    $lnk.Description = 'Talestow: write fiction offline'
    $lnk.Save()
    Write-Host "Shortcut: $(Join-Path $dir 'Talestow.lnk')"
}
