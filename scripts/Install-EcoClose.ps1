$ErrorActionPreference='Stop'
try {
    $root=Split-Path -Parent $PSScriptRoot
    $source=Join-Path $PSScriptRoot 'EcoClose-WPF.ps1'
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) {throw 'Extract the complete ZIP first.'}
    $dest=Join-Path $env:LOCALAPPDATA 'EcoClose'
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $ui=Join-Path $dest 'EcoClose-WPF.ps1'
    if(Test-Path $ui){Copy-Item $ui ($ui+'.'+(Get-Date -Format yyyyMMdd_HHmmssfff)+'.bak')}
    Copy-Item -LiteralPath $source -Destination $ui -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'EcoClose-Suite.xaml') -Destination $dest -Force
    $ico=Join-Path $root 'assets\EcoClose.ico'
    $installedIcon=Join-Path $dest 'EcoClose.ico'
    if(Test-Path $ico){Copy-Item $ico $installedIcon -Force}
    $shell=New-Object -ComObject WScript.Shell
    $desktop=[Environment]::GetFolderPath('DesktopDirectory')
    $link=Join-Path $desktop 'EcoClose.lnk'
    if(Test-Path $link){Copy-Item $link (Join-Path $dest ('Shortcut_'+(Get-Date -Format yyyyMMdd_HHmmssfff)+'.lnk'))}
    $s=$shell.CreateShortcut($link)
    $s.TargetPath=Join-Path $PSHOME 'powershell.exe'
    $s.Arguments='-NoProfile -STA -WindowStyle Hidden -File "'+$ui+'"'
    $s.WorkingDirectory=$dest
    if(Test-Path $installedIcon){$s.IconLocation="$installedIcon,0"}
    $s.Save()
    Write-Host 'EcoClose installed. Open EcoClose from your desktop.'
    Write-Host 'No startup tasks or services installed.'
} catch {Write-Error $_ -ErrorAction Continue;exit 1}
