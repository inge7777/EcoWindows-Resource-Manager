#requires -Version 5.1
[CmdletBinding()]
param([ValidateSet('Plan','Prepare','Restore')][string]$Action='Plan')
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$key='HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'
$machine='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$root='D:\ecowindos2\Recuperacion'
$backup=Join-Path $root 'Shell-Anterior.json'
$pilot=Join-Path $root 'Shell-Pilot-Explorer.json'
$rusty=Join-Path $env:USERPROFILE 'ECO-Software\RustyFiles\1.2.2\current\rustyfiles.exe'
$expected='"'+$rusty+'" --shell --mode shell'
foreach($p in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\System','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System')){
    if(Test-Path -LiteralPath $p){if((Get-Item -LiteralPath $p).GetValueNames() -contains 'Shell'){throw 'Policy-controlled shell; stop.'}}
}
if ((Get-ItemProperty -LiteralPath $machine -Name Shell).Shell -ne 'explorer.exe') { throw 'Unexpected machine shell; stop.' }
$current=(Get-ItemProperty -LiteralPath $key -Name Shell).Shell
if ((Get-Item -LiteralPath $key).GetValueKind('Shell') -ne [Microsoft.Win32.RegistryValueKind]::String) { throw 'Unexpected value type; stop.' }
if(-not (Test-Path -LiteralPath $rusty -PathType Leaf)){throw 'RustyFiles fallback is missing.'}
if(-not(Test-Path -LiteralPath (Join-Path $env:WINDIR 'explorer.exe') -PathType Leaf)){throw 'Explorer missing.'}
$b=Get-Content -LiteralPath $backup -Raw | ConvertFrom-Json
if($b.ShellAnterior -ne $expected -or $b.Usuario -ne $env:USERNAME){throw 'Backup does not match the expected user and RustyFiles shell.'}
switch($Action){
    'Plan' {
        [pscustomobject]@{Current=$current;Previous=$b.ShellAnterior;Machine='explorer.exe';Action='Read only';Next='Prepare, then manually sign out after saving work'}
    }
    'Prepare' {
        if($current -ne $expected){throw 'Current shell changed since backup; stop.'}
        if(Test-Path -LiteralPath $pilot){throw 'Pilot record already exists; inspect it first.'}
        @{previous=$current;pilot='explorer.exe';user=$env:USERNAME;sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;time=(Get-Date).ToString('o')} | ConvertTo-Json | Set-Content -LiteralPath $pilot -Encoding UTF8
        Set-ItemProperty -LiteralPath $key -Name Shell -Value 'explorer.exe'
        if((Get-ItemProperty -LiteralPath $key -Name Shell).Shell -ne 'explorer.exe'){throw 'Verification failed.'}
        Write-Host 'Explorer prepared for next sign-in. No process closed. Save work, then sign out manually.'
    }
    'Restore' {
        $r=Get-Content -LiteralPath $pilot -Raw | ConvertFrom-Json
        if($r.previous -ne $expected -or $r.pilot -ne 'explorer.exe' -or $r.sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){throw 'Invalid pilot backup.'}
        if($current -ne 'explorer.exe'){throw 'Current shell differs from the pilot; do not overwrite.'}
        Set-ItemProperty -LiteralPath $key -Name Shell -Value $r.previous
        if((Get-ItemProperty -LiteralPath $key -Name Shell).Shell -ne $expected){throw 'Restore verification failed.'}
        Write-Host 'RustyFiles restored for next sign-in. Save work, then sign out manually.'
    }
}
