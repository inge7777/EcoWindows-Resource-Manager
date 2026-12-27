#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Plan','Apply','Restore','Status')][string]$Action = 'Plan',
    [ValidateSet('Game','CAD')][string]$Profile = 'Game',
    [string]$ConfigPath = (Join-Path $env:USERPROFILE 'ECO-Software\RustyFiles\1.2.2\data\settings.toml')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false, $true)
$config = [IO.Path]::GetFullPath($ConfigPath)
if ([IO.Path]::GetFileName($config) -ne 'settings.toml') { throw 'Expected settings.toml' }
$journal = "$config.ecowindows-profile.json"
$lockPath = "$config.ecowindows-profile.lock"

function Assert-RegularPath([string]$Path) {
    $p = $Path
    while ($p) {
        if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Reparse point refused: $p" }
        $parent = Split-Path -Parent $p
        if (!$parent -or $parent -eq $p) { break }
        $p = $parent
    }
}

function Read-Config {
    Assert-RegularPath $config
    if (!(Test-Path -LiteralPath $config -PathType Leaf)) { throw 'Settings file missing' }
    if ((Get-Item -LiteralPath $config).Length -gt 20MB) { throw 'Settings file too large' }
    [IO.File]::ReadAllText($config, $utf8)
}

$perfRx = '(?m)^(dock_performance[ \t]*=[ \t]*)(true|false)([ \t]*)(?=\r?$)'
$magRx = '(?m)^(dock_magnify[ \t]*=[ \t]*)("(?:off|subtle|full)")([ \t]*)(?=\r?$)'
function Get-Values([string]$Text) {
    $a = [regex]::Matches($Text,$perfRx)
    $b = [regex]::Matches($Text,$magRx)
    if ($a.Count -ne 1 -or $b.Count -ne 1) { throw 'Missing, duplicate or unsupported dock settings; no changes made' }
    # Also reject duplicate assignments which don't match the supported value pattern.
    if ([regex]::Matches($Text,'(?m)^[ \t]*dock_performance[ \t]*=').Count -ne 1 -or [regex]::Matches($Text,'(?m)^[ \t]*dock_magnify[ \t]*=').Count -ne 1) { throw 'Ambiguous settings' }
    [pscustomobject]@{ performance=$a[0].Groups[2].Value; magnify=$b[0].Groups[2].Value.Trim('"') }
}
function Same-Values($A,$B) { $A.performance -ceq $B.performance -and $A.magnify -ceq $B.magnify }
function Set-Values([string]$Text,$Values) {
    if ($Values.performance -cnotin @('true','false') -or $Values.magnify -cnotin @('off','subtle','full')) { throw 'Invalid values' }
    $text2 = [regex]::Replace($Text, $perfRx, ('${1}'+$Values.performance+'${3}'))
    [regex]::Replace($text2, $magRx, ('${1}"'+$Values.magnify+'"${3}'))
}
function Safely-Replace([string]$Original,[string]$NewText) {
    if ($Original -ceq $NewText) { return }
    $id = [guid]::NewGuid().ToString('N')
    $tmp = "$config.eco-tmp-$id"
    $backup = "$config.eco-backup-$id"
    try {
        [IO.File]::WriteAllText($tmp,$NewText,$utf8)
        if ((Read-Config) -cne $Original) { throw 'Settings changed concurrently; retry after closing settings UI' }
        [IO.File]::Replace($tmp,$config,$backup)
        if ((Read-Config) -cne $NewText) { throw 'Settings changed after write; inspect backup and journal' }
    } finally {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
    }
}
function Read-Journal {
    Assert-RegularPath $journal
    if (!(Test-Path -LiteralPath $journal)) { return $null }
    if ((Get-Item -LiteralPath $journal).Length -gt 8192) { throw 'Unexpected profile journal size' }
    $r = [IO.File]::ReadAllText($journal,$utf8) | ConvertFrom-Json
    if ($r.schema -ne 1 -or $r.config -ne $config -or $r.sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or $r.profile -cnotin @('Game','CAD') -or $r.previous.performance -cnotin @('true','false') -or $r.previous.magnify -cnotin @('off','subtle','full') -or $r.applied.performance -cne 'true' -or $r.applied.magnify -cne 'off') { throw 'Invalid or foreign journal' }
    $r
}

Assert-RegularPath $config
Assert-RegularPath $journal
$target = [pscustomobject]@{performance='true';magnify='off'}
if ($Action -in @('Plan','Status')) {
    $now = Get-Values (Read-Config)
    $record = Read-Journal
    $state = if (!$record) {'Idle'} elseif (Same-Values $now $record.applied) {'Applied'} elseif (Same-Values $now $record.previous) {'InterruptedOrRestored'} else {'Conflict'}
    [pscustomobject]@{action=$Action;profile=$Profile;config=$config;state=$state;current=$now;proposed=$target;journal=$journal;notes='No changes. Game and CAD use the same conservative visual settings; no services or processes changed.'}
    return
}

Assert-RegularPath $lockPath
$lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    $original = Read-Config
    $now = Get-Values $original
    $record = Read-Journal
    if ($Action -eq 'Apply') {
        if ($record) { throw 'There is an existing profile journal. Restore or investigate it first.' }
        if (Same-Values $now $target) { Write-Output 'Already in the target visual state; nothing written.'; return }
        $record = @{schema=1;config=$config;sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;profile=$Profile;previous=$now;applied=$target;created=(Get-Date).ToString('o')}
        $bytes = $utf8.GetBytes(($record | ConvertTo-Json -Depth 5))
        $f = [IO.File]::Open($journal,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $f.Write($bytes,0,$bytes.Length); $f.Flush($true) } finally { $f.Dispose() }
        Safely-Replace $original (Set-Values $original $target)
        Write-Output "Applied $Profile. Restore manually when finished."
    } elseif ($Action -eq 'Restore') {
        if (!$record) { Write-Output 'No active profile journal.'; return }
        if (Same-Values $now $record.previous) {
            # The original values are already in place (including interrupted apply).
        } elseif (Same-Values $now $record.applied) {
            Safely-Replace $original (Set-Values $original $record.previous)
        } else {
            throw 'Settings changed while profile was active; refuse to overwrite user edits. Journal and backups retained.'
        }
        [IO.File]::Move($journal, "$journal.restored-$([guid]::NewGuid().ToString('N'))")
        Write-Output 'Original visual settings restored; other settings preserved.'
    }
} finally { $lock.Dispose() }
