#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Idle','CAD','Game','Browser','Custom')][string]$Scenario='Idle',
    [ValidateRange(1,10)][int]$SampleSeconds=2,
    [switch]$Save
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Get-Sample {
    $items=@{}
    foreach ($p in Get-Process) {
        try {
            $cpu=$p.CPU
            if ($null -eq $cpu) { continue }
            $items[$p.Id]=[pscustomobject]@{name=$p.ProcessName;cpu=[double]$cpu;start=$p.StartTime.Ticks;memory=[double]$p.WorkingSet64}
        } catch { } # protected process or process exited
    }
    return ,$items
}
$a=Get-Sample
$t=[Diagnostics.Stopwatch]::StartNew()
Start-Sleep -Seconds $SampleSeconds
$b=Get-Sample
$t.Stop()
$elapsed=$t.Elapsed.TotalSeconds
$cores=[Environment]::ProcessorCount
$rows=@(foreach($id in $b.Keys) {
    if ($a.ContainsKey($id) -and $a[$id].start -eq $b[$id].start) {
        $delta=$b[$id].cpu-$a[$id].cpu
        if ($delta -lt 0) { continue }
        [pscustomobject]@{name=$b[$id].name;pid=$id;cpuPct=[math]::Round(100*$delta/($elapsed*$cores),2);workingSetMiB=[math]::Round($b[$id].memory/1MB,1)}
    }
})
$os=Get-CimInstance Win32_OperatingSystem
$gpu=@()
$gpuStatus='Unavailable'
try {
    $gpu=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop |
        Sort-Object UtilizationPercentage -Descending | Select-Object -First 10 Name,UtilizationPercentage)
    if ($gpu.Count) { $gpuStatus='Per-engine samples, not total GPU usage' }
} catch { }
$report=[ordered]@{
    time=(Get-Date).ToString('o');scenario=$Scenario;sampleSeconds=[math]::Round($elapsed,2)
    cpuName=@(Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name)
    logicalProcessors=$cores;freeMemoryMiB=[math]::Round($os.FreePhysicalMemory/1024,1)
    video=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion)
    disks=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID,FileSystem,Size,FreeSpace)
    topCpu=@($rows | Sort-Object cpuPct -Descending | Select-Object -First 12)
    topMemory=@($rows | Sort-Object workingSetMiB -Descending | Select-Object -First 12)
    gpuStatus=$gpuStatus;gpuEngines=$gpu
    notes='Read-only snapshots; protected, newly started or exited processes may be omitted. No FPS measurement.'
}
$json=$report | ConvertTo-Json -Depth 6
$json
if ($Save) {
    $file=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ("ECOWindows-diagnostic-"+[guid]::NewGuid().ToString('N')+'.json')
    $json | Set-Content -LiteralPath $file -Encoding UTF8
    Write-Host "Saved locally: $file"
}
