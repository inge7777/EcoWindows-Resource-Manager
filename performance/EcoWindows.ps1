#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Plan','Install','Snapshot','Benchmark','StageUpstream','Recover')][string]$Action = 'Plan',
    [ValidateSet('Monitor','Search','Both')][string]$Module = 'Both',
    [ValidateRange(5,120)][int]$Seconds = 15,
    [ValidateSet('Idle','CAD','Game','Browser','Custom')][string]$Scenario = 'Idle',
    [switch]$ReviewedUpstream
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Repo = Split-Path $PSScriptRoot -Parent
$Root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ECOWindowsPerformance'
$Version = Join-Path $Root 'v0.1.0'
$Pin = 'beaaad326db33bc8de9539b843e2f2372014a1c1'
function Assert-NoReparse([string]$Path) {
    $p = [IO.Path]::GetFullPath($Path)
    while ($p) {
        if (Test-Path -LiteralPath $p) {
            if ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Reparse point refused: $p"
            }
        }
        $next = Split-Path $p -Parent
        if (-not $next -or $next -eq $p) { break }
        $p = $next
    }
}
function Invoke-Checked([string]$Exe,[string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe failed: $LASTEXITCODE" }
}
function Is-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Read-Reg([string]$Key,[string]$Name) {
    if (-not (Test-Path -LiteralPath $Key)) { return '<absent>' }
    $v = Get-ItemProperty -LiteralPath $Key
    $p = $v.PSObject.Properties[$Name]
    if ($null -eq $p) { return '<absent>' }
    [string]$p.Value
}
function Get-State {
    $if = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
    $ifeo = [ordered]@{}
    foreach ($name in @('taskmgr.exe','explorer.exe','SearchHost.exe','SearchApp.exe','StartMenuExperienceHost.exe','ShellExperienceHost.exe','TextInputHost.exe')) {
        $ifeo[$name] = Read-Reg (Join-Path $if $name) 'Debugger'
    }
    $defender = $null
    try { $defender = Get-MpComputerStatus | Select-Object AntivirusEnabled,RealTimeProtectionEnabled } catch { }
    $service = Get-CimInstance Win32_Service -Filter "Name='WSearch'" -ErrorAction SilentlyContinue
    $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match '^(rs-search|rtaskmgr|WinRust|RustyFiles)' } | Select-Object TaskName,TaskPath,State | Sort-Object TaskPath,TaskName)
    [ordered]@{
        time = (Get-Date).ToString('o')
        os = (Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,OSArchitecture)
        shellUser = Read-Reg 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' 'Shell'
        shellMachine = Read-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' 'Shell'
        ifeo = $ifeo
        defender = $defender
        windowsSearch = $service | Select-Object Name,StartMode,State
        tasks = $tasks
        disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID,FileSystem,Size,FreeSpace)
        processes = @(Get-Process | Where-Object { $_.ProcessName -match 'rustyfiles|shellguard|ecoagent|ecobrowser|explorer|blender|freecad|league|riot' } | Select-Object ProcessName,Id,WorkingSet64)
    }
}
function Save-LocalJson($Object,[string]$Prefix) {
    Assert-NoReparse $Root
    New-Item -ItemType Directory -Path $Root -Force | Out-Null
    $path = Join-Path $Root ("$Prefix-" + [guid]::NewGuid().ToString('N') + '.json')
    $Object | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
    Write-Host "Saved locally: $path"
}
function Build-Own {
    if ($Module -in @('Monitor','Both')) {
        Invoke-Checked cargo @('test','--locked','--manifest-path',(Join-Path $Repo 'Cargo.toml'))
        Invoke-Checked cargo @('build','--release','--locked','--target','x86_64-pc-windows-msvc','--manifest-path',(Join-Path $Repo 'Cargo.toml'))
    }
    if ($Module -in @('Search','Both')) {
        Invoke-Checked cargo @('test','--locked','--manifest-path',(Join-Path $PSScriptRoot 'Cargo.toml'))
        Invoke-Checked cargo @('build','--release','--locked','--target','x86_64-pc-windows-msvc','--manifest-path',(Join-Path $PSScriptRoot 'Cargo.toml'))
    }
}
Assert-NoReparse $Root
switch ($Action) {
    'Plan' {
        [pscustomobject]@{ root=$Root; module=$Module; admin=(Is-Admin); upstreamCommit=$Pin; changes='None'; upstream='Stage only, no execution'; state=(Get-State) } | ConvertTo-Json -Depth 10
    }
    'Snapshot' { Save-LocalJson (Get-State) 'state' }
    'Install' {
        if (Test-Path -LiteralPath $Version) { throw 'Version already present. Recover it before reinstalling.' }
        if ($env:CARGO_TARGET_DIR -or $env:CARGO_BUILD_TARGET_DIR) { throw 'Unset Cargo target overrides before building.' }
        Save-LocalJson (Get-State) 'before-install'
        Build-Own
        $stage = Join-Path $Root ('install-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stage | Out-Null
        $outputs = @()
        if ($Module -in @('Monitor','Both')) { $outputs += (Join-Path $Repo 'target\x86_64-pc-windows-msvc\release\ResourceManager.exe') }
        if ($Module -in @('Search','Both')) { $outputs += (Join-Path $PSScriptRoot 'target\x86_64-pc-windows-msvc\release\eco-search.exe') }
        foreach ($item in $outputs) { Copy-Item -LiteralPath $item -Destination $stage }
        $files = @(Get-ChildItem -LiteralPath $stage -File | ForEach-Object { @{name=$_.Name; sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash} })
        @{ owner='ECOWindowsPerformance'; version='0.1.0'; files=$files } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding UTF8
        Move-Item -LiteralPath $stage -Destination $Version
        Save-LocalJson (Get-State) 'after-install'
        Write-Host "Installed only own tools: $Version"
    }
    'Benchmark' {
        $rows = @()
        for ($i=0; $i -lt $Seconds; $i++) {
            $os = Get-CimInstance Win32_OperatingSystem
            $cpu = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
            $disk = @(Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk | Where-Object Name -ne '_Total' | Select-Object Name,PercentDiskTime,DiskBytesPersec)
            $rows += [pscustomobject]@{time=(Get-Date).ToString('o');cpuPct=$cpu.PercentProcessorTime; freeRamMiB=[math]::Round($os.FreePhysicalMemory/1024,1); disk=$disk}
            Start-Sleep -Seconds 1
        }
        Save-LocalJson @{scenario=$Scenario; samples=$rows; state=(Get-State)} 'benchmark'
    }
    'StageUpstream' {
        if (-not $ReviewedUpstream) { throw 'Review pinned source and dependency audit first; then explicitly pass -ReviewedUpstream.' }
        if (Is-Admin) { throw 'Run upstream builds as a standard user, preferably in a disposable VM.' }
        if ($env:CARGO_TARGET_DIR -or $env:CARGO_BUILD_TARGET_DIR) { throw 'Unset Cargo target overrides.' }
        $stage = Join-Path $Root ('candidate-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stage -Force | Out-Null
        $source = Join-Path $stage 'source'
        Invoke-Checked git @('clone','--no-checkout','https://github.com/HuhDept/WinRust.git',$source)
        Invoke-Checked git @('-C',$source,'checkout','--detach',$Pin)
        $actual = (& git -C $source rev-parse HEAD)
        if ($LASTEXITCODE -ne 0 -or $actual -ne $Pin) { throw 'Commit verification failed.' }
        $rs = Join-Path $source 'plugins\rust-search\Cargo.toml'
        $tm = Join-Path $source 'Cargo.toml'
        # cargo audit must already be installed from a trusted source. No automatic installer.
        Push-Location $source
        try {
            Invoke-Checked cargo @('audit','--file','Cargo.lock')
            Invoke-Checked cargo @('audit','--file','plugins/rust-search/Cargo.lock')
            if ($Module -in @('Monitor','Both')) { Invoke-Checked cargo @('build','--locked','--release','--target','x86_64-pc-windows-msvc','-p','rtaskmgr-win32','--manifest-path',$tm) }
            if ($Module -in @('Search','Both')) { Invoke-Checked cargo @('build','--locked','--release','--target','x86_64-pc-windows-msvc','--bin','rs','--manifest-path',$rs) }
        } finally { Pop-Location }
        $bins = @()
        if ($Module -in @('Monitor','Both')) { $bins += (Join-Path $source 'target\x86_64-pc-windows-msvc\release\rtaskmgr-win32.exe') }
        if ($Module -in @('Search','Both')) { $bins += (Join-Path $source 'plugins\rust-search\target\x86_64-pc-windows-msvc\release\rs.exe') }
        $hashes = @($bins | ForEach-Object { Get-FileHash -LiteralPath $_ -Algorithm SHA256 | Select-Object Path,Hash })
        @{commit=$Pin; status='QUARANTINED - NOT APPROVED FOR EXECUTION'; files=$hashes} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $stage 'candidate.json') -Encoding UTF8
        Write-Host "Staged only: $stage. Nothing launched or registered."
    }
    'Recover' {
        if (-not (Test-Path -LiteralPath $Version)) { Write-Host 'No own installation found.'; break }
        Assert-NoReparse $Version
        $manifest = Get-Content -LiteralPath (Join-Path $Version 'manifest.json') -Raw | ConvertFrom-Json
        if ($manifest.owner -ne 'ECOWindowsPerformance' -or $manifest.version -ne '0.1.0') { throw 'Unknown installation; stop.' }
        # Never remove anything recursively or restore unrelated registry values.
        $archive = Join-Path $Root ('recovered-' + [guid]::NewGuid().ToString('N'))
        Move-Item -LiteralPath $Version -Destination $archive
        Save-LocalJson (Get-State) 'recovery'
        Write-Host "Own installation moved to $archive; Windows and existing tools untouched."
    }
}
