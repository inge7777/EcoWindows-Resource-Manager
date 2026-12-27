#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'EcoProfile.ps1'
$dir = Join-Path ([IO.Path]::GetTempPath()) ('eco-profile-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
$cfg = Join-Path $dir 'settings.toml'
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Assert([bool]$Condition,[string]$Message) { if (!$Condition) { throw $Message } }
function Must-Fail([scriptblock]$Block) { $failed=$false; try { & $Block | Out-Null } catch { $failed=$true }; Assert $failed 'Expected failure' }
try {
    $initial = "dock_position = `"right`"`r`ndock_performance = false`r`ndock_magnify = `"full`"`r`nname_index = true`r`n"
    [IO.File]::WriteAllText($cfg,$initial,$utf8)
    $plan = & $script -Action Plan -ConfigPath $cfg
    Assert ($plan.state -eq 'Idle') 'Plan state'
    Assert ([IO.File]::ReadAllText($cfg) -ceq $initial) 'Plan must not change data'
    Assert (!(Test-Path "$cfg.ecowindows-profile.json")) 'Plan must not journal'
    & $script -Action Apply -Profile Game -ConfigPath $cfg
    $state = & $script -Action Status -ConfigPath $cfg
    Assert ($state.state -eq 'Applied') 'Apply state'
    $after = [IO.File]::ReadAllText($cfg)
    Assert ($after.Contains('dock_performance = true') -and $after.Contains('dock_magnify = "off"')) 'Game values'
    Assert ($after.Contains('dock_position = "right"')) 'Preserve edge'
    Must-Fail { & $script -Action Apply -Profile CAD -ConfigPath $cfg }
    # Simulate an unrelated user edit while profile active.
    [IO.File]::WriteAllText($cfg,$after.Replace('name_index = true','name_index = false'),$utf8)
    & $script -Action Restore -ConfigPath $cfg
    Assert ([IO.File]::ReadAllText($cfg) -ceq $initial.Replace('name_index = true','name_index = false')) 'Restore must preserve unrelated edit'
    & $script -Action Apply -Profile CAD -ConfigPath $cfg
    $after = [IO.File]::ReadAllText($cfg)
    [IO.File]::WriteAllText($cfg,$after.Replace('dock_magnify = "off"','dock_magnify = "subtle"'),$utf8)
    Must-Fail { & $script -Action Restore -ConfigPath $cfg }
    Assert ((Test-Path "$cfg.ecowindows-profile.json")) 'Conflict journal retained'
    [IO.File]::WriteAllText($cfg,$after,$utf8)
    & $script -Action Restore -ConfigPath $cfg
    [IO.File]::WriteAllText($cfg,$initial+"dock_magnify = `"subtle`"`r`n",$utf8)
    Must-Fail { & $script -Action Apply -ConfigPath $cfg }
    Write-Host 'Profile fixture tests passed.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
