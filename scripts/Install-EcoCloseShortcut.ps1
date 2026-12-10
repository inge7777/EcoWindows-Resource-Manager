# Run once from a cloned repository, as the normal desktop user.
# Creates new opt-in shortcuts, never overwrites existing shortcuts.
param([Parameter(Mandatory=$true)][string]$Executable,
      [Parameter(Mandatory=$true)][string]$Name)
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9 _-]+$') { throw 'Invalid shortcut name' }
$exe=(Resolve-Path -LiteralPath $Executable).Path
if ([IO.Path]::GetExtension($exe) -ne '.exe') { throw 'Expected direct executable' }
$root=Split-Path -Parent $PSScriptRoot
cargo build --manifest-path "$root\Cargo.toml" --release --bin ecoclose --offline
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
$launcher=Join-Path $root 'target\release\ecoclose.exe'
$desktop=[Environment]::GetFolderPath('DesktopDirectory')
$link=Join-Path $desktop "$Name - EcoClose.lnk"
if (Test-Path -LiteralPath $link) { throw 'Shortcut already exists' }
$shell=New-Object -ComObject WScript.Shell
$s=$shell.CreateShortcut($link)
$s.TargetPath=$launcher
$s.Arguments='--exclusive "'+$exe+'"'
$s.WorkingDirectory=Split-Path -Parent $exe
$s.IconLocation="$exe,0"
$s.WindowStyle=7
$s.Save()
Write-Host "Created: $link"
