#requires -Version 5.1
[CmdletBinding()]
param([ValidateRange(1,30)][int]$Samples=3,[switch]$Save)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Read-KeyValue([string]$Key,[string]$Value) {
    if (-not (Test-Path -LiteralPath $Key)) { return @{key=$Key;name=$Value;present=$false} }
    $k=Get-Item -LiteralPath $Key
    if ($k.GetValueNames() -notcontains $Value) { return @{key=$Key;name=$Value;present=$false} }
    @{key=$Key;name=$Value;present=$true;kind=[string]$k.GetValueKind($Value);value=$k.GetValue($Value,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)}
}
$registry=@(
    Read-KeyValue 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' 'Shell'
    Read-KeyValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' 'Shell'
    Read-KeyValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' 'AutoRestartShell'
    Read-KeyValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\System' 'Shell'
    Read-KeyValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'Shell'
)
$exe=Join-Path $PSScriptRoot 'eco-shellcheck.exe'
$probe=@(& $exe --samples $Samples)
if ($LASTEXITCODE -ne 0) { throw 'Native shell observation failed.' }
$procs=@(Get-Process | Where-Object { $_.ProcessName -match '^(explorer|rustyfiles|rustyfiles-shellguard|reshell|rs-shell|rust-explorer|topbar)$' } | Select-Object ProcessName,Id,SessionId,WorkingSet64)
$guardCandidates=@()
$known=Join-Path $env:USERPROFILE 'ECO-Software\RustyFiles\1.2.2\current\rustyfiles-shellguard.exe'
if (Test-Path -LiteralPath $known -PathType Leaf) {
    $guardCandidates+=@{path=$known;sha256=(Get-FileHash -LiteralPath $known -Algorithm SHA256).Hash;signature=[string](Get-AuthenticodeSignature -LiteralPath $known).Status}
}
$report=[ordered]@{time=(Get-Date).ToString('o');session=(Get-Process -Id $PID).SessionId;registry=$registry;processes=$procs;knownGuard=$guardCandidates;nativeObservation=$probe;decision='READ_ONLY; migration requires a separate reviewed backup and explicit activation';notes='No changes. Missing or hidden tray can be normal in remote or custom sessions. Snapshot is not an automatic restore script.'}
$json=$report | ConvertTo-Json -Depth 8
$json
if ($Save) {
    $path=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('ECOWindows-shell-readiness-'+[guid]::NewGuid().ToString('N')+'.json')
    $json | Set-Content -LiteralPath $path -Encoding UTF8
    Write-Host "Saved locally: $path"
}
