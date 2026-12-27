#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Plan','Install','Verify','Recover')][string]$Action = 'Plan',
    [ValidateSet('Monitor','Search','Both')][string]$Module = 'Both',
    [ValidatePattern('^[0-9a-fA-F]{40}$')][string]$ExpectedCommit
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ECOWindowsPerformance'
$Dest = Join-Path $Root 'v0.3.0'
$Allowed = @('ResourceManager.exe','eco-search.exe','eco-shellcheck.exe','EcoShellReadiness.ps1','EcoDiagnostics.ps1','Install-EcoPerformance.ps1','README.txt')
function Assert-NoLink([string]$Path) {
    $p = [IO.Path]::GetFullPath($Path)
    while ($p) {
        if (Test-Path -LiteralPath $p) {
            if ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refused reparse point: $p" }
        }
        $n = Split-Path -Parent $p
        if (-not $n -or $n -eq $p) { break }
        $p = $n
    }
}
function Read-Manifest([string]$Folder,[string]$Kind) {
    Assert-NoLink $Folder
    $mp = Join-Path $Folder 'manifest.json'
    Assert-NoLink $mp
    $m = Get-Content -LiteralPath $mp -Raw | ConvertFrom-Json
    if ($m.owner -ne 'ECOWindowsPerformance' -or $m.version -ne '0.3.0' -or $m.kind -ne $Kind -or $m.commit -notmatch '^[0-9a-fA-F]{40}$') { throw 'Invalid manifest or incompatible package.' }
    if ($ExpectedCommit -and $m.commit -ne $ExpectedCommit) { throw 'Source commit mismatch.' }
    $seen = @()
    foreach ($f in $m.files) {
        if ($f.name -cnotin $Allowed -or $seen -contains $f.name -or $f.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Unknown, duplicate or invalid manifest entry.' }
        $seen += $f.name
        $p = Join-Path $Folder $f.name
        Assert-NoLink $p
        if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $f.sha256) { throw "Integrity check failed: $($f.name)" }
    }
    $mandatory = @('eco-shellcheck.exe','EcoShellReadiness.ps1','EcoDiagnostics.ps1','Install-EcoPerformance.ps1','README.txt')
    if ($Kind -eq 'package') { $mandatory = $Allowed }
    elseif (($seen -notcontains 'ResourceManager.exe') -and ($seen -notcontains 'eco-search.exe')) { throw 'No installed module.' }
    foreach ($n in $mandatory) { if ($seen -notcontains $n) { throw "Missing entry: $n" } }
    return $m
}
Assert-NoLink $Root
Assert-NoLink $Dest
switch ($Action) {
    'Plan' {
        $m = Read-Manifest $PSScriptRoot 'package'
        [pscustomobject]@{ sourceCommit=$m.commit; version=$m.version; destination=$Dest; module=$Module; alreadyInstalled=(Test-Path -LiteralPath $Dest); change='none'; files=$m.files }
    }
    'Install' {
        if (-not [Environment]::Is64BitOperatingSystem) { throw 'Windows x64 is required.' }
        if (-not $ExpectedCommit) { throw 'Supply the commit shown on the trusted GitHub Actions run using -ExpectedCommit.' }
        if (Test-Path -LiteralPath $Dest) { throw 'Version already installed. Verify or recover it first.' }
        $m = Read-Manifest $PSScriptRoot 'package'
        New-Item -ItemType Directory -Path $Root -Force | Out-Null
        $stage = Join-Path $Root ('stage-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stage | Out-Null
        $files = @()
        foreach ($f in $m.files) {
            if (($f.name -eq 'ResourceManager.exe' -and $Module -eq 'Search') -or ($f.name -eq 'eco-search.exe' -and $Module -eq 'Monitor')) { continue }
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f.name) -Destination (Join-Path $stage $f.name)
            $files += $f
        }
        @{owner=$m.owner; version=$m.version; kind='installed'; commit=$m.commit; files=$files} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding UTF8
        $null = Read-Manifest $stage 'installed'
        [IO.Directory]::Move($stage,$Dest)
        Write-Host "Installed and verified: $Dest"
        Write-Host 'No services, tasks, shell, registry, Defender or PATH settings changed.'
    }
    'Verify' {
        $m = Read-Manifest $Dest 'installed'
        [pscustomobject]@{status='Integrity OK';sourceCommit=$m.commit;destination=$Dest;files=$m.files}
    }
    'Recover' {
        if (-not (Test-Path -LiteralPath $Dest)) { Write-Host 'No v0.3.0 installation.'; break }
        $null = Read-Manifest $Dest 'installed'
        $archive = Join-Path $Root ('recovered-v0.3.0-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::Move($Dest,$archive)
        Write-Host "Recovered without deleting files: $archive"
    }
}
