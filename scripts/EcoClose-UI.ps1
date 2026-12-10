# EcoClose UI - on demand, no resident monitor.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference='Stop'
[Windows.Forms.Application]::EnableVisualStyles()
$f=New-Object Windows.Forms.Form
$f.Text='EcoClose | Resource Manager'
$f.Size=New-Object Drawing.Size(850,590)
$f.MinimumSize=$f.Size
$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(22,32,46)
$f.ForeColor=[Drawing.Color]::White
$f.Font=New-Object Drawing.Font('Segoe UI',10)
$icon=Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\EcoClose.ico'
if(Test-Path $icon){$f.Icon=New-Object Drawing.Icon($icon)}
$title=New-Object Windows.Forms.Label
$title.Text='ECOCLOSE  |  Control seguro de recursos'
$title.Font=New-Object Drawing.Font('Segoe UI',18,[Drawing.FontStyle]::Bold)
$title.SetBounds(20,15,790,40)
$f.Controls.Add($title)
$summary=New-Object Windows.Forms.Label
$summary.SetBounds(20,60,790,45)
$f.Controls.Add($summary)
$log=New-Object Windows.Forms.TextBox
$log.Multiline=$true
$log.ReadOnly=$true
$log.ScrollBars='Both'
$log.WordWrap=$false
$log.BackColor=[Drawing.Color]::FromArgb(35,47,62)
$log.ForeColor=[Drawing.Color]::White
$log.SetBounds(20,115,790,340)
$log.Anchor='Top, Bottom, Left, Right'
$f.Controls.Add($log)
function Write-Log([string]$s){$log.AppendText($s+[Environment]::NewLine)}
function Snapshot {
    $os=Get-CimInstance Win32_OperatingSystem
    $summary.Text=('RAM disponible: {0:N2} GiB   |   Procesos: {1}' -f ($os.FreePhysicalMemory/1MB),@(Get-Process).Count)
    $all=@(Get-Process)
    Write-Log ('--- '+(Get-Date -Format 'HH:mm:ss')+' ---')
    Write-Log 'Ventanas visibles o minimizadas (se conservan):'
    $all | Where-Object {$_.MainWindowHandle -ne 0 -and $_.Id -ne $PID} | Sort-Object ProcessName | ForEach-Object {Write-Log ("  {0}  PID {1}" -f $_.ProcessName,$_.Id)}
    Write-Log 'Otros procesos: no se presume que esten abandonados por no tener ventana.'
}
function Candidates {
    # Strict allowlist: Brave updater crash handlers only, never browser engines.
    # No arbitrary names, no services, no system or security processes.
    $all=@(Get-CimInstance Win32_Process)
    if($all | Where-Object {$_.Name -match '^(brave|braveupdate|bravesoftwareupdate|updater|setup)\.exe$'}){return}
    foreach($p in $all){
        if($p.Name -notmatch '^BraveCrashHandler(64)?\.exe$'){continue}
        if($p.ExecutablePath -notmatch '^[A-Za-z]:\\Program Files \(x86\)\\BraveSoftware\\Update\\[^\\]+\\BraveCrashHandler(64)?\.exe$'){continue}
        if($all | Where-Object {$_.ProcessId -eq $p.ParentProcessId}){continue}
        if($p.SessionId -ne (Get-Process -Id $PID).SessionId){continue}
        $p
    }
}
function Add-Button($caption,$x,$handler){
    $b=New-Object Windows.Forms.Button
    $b.Text=$caption
    $b.SetBounds($x,470,190,42)
    $b.Anchor='Bottom, Left'
    $b.FlatStyle='Flat'
    $b.BackColor=[Drawing.Color]::FromArgb(28,85,105)
    $b.Add_Click($handler)
    $f.Controls.Add($b)
}
Add-Button 'Analizar' 20 {
    try {
        $log.Clear(); Snapshot
        $c=@(Candidates)
        Write-Log ("Agentes candidatos verificados: "+$c.Count)
        foreach($p in $c){Write-Log ("  "+$p.Name+" PID "+$p.ProcessId)}
    } catch {Write-Log ("ERROR: "+$_.Exception.Message)}
}
Add-Button 'Optimizar seguro' 220 {
    try {
        $log.Clear(); Snapshot
        $c=@(Candidates)
        if(!$c.Count){Write-Log 'Sin candidatos seguros. No se cerro ningun proceso.'}
        elseif([Windows.Forms.MessageBox]::Show("Cerrar $($c.Count) agentes residuales de Brave? No se cerraran navegadores ni servicios.","EcoClose",'YesNo','Question') -eq 'Yes'){
            foreach($p in $c){
                try{
                    $again=@(Candidates | Where-Object {$_.ProcessId -eq $p.ProcessId -and $_.CreationDate -eq $p.CreationDate -and $_.ExecutablePath -eq $p.ExecutablePath})
                    if($again.Count -ne 1){Write-Log "OMITIDO: PID $($p.ProcessId) cambio.";continue}
                    $proc=Get-Process -Id $p.ProcessId -ErrorAction Stop
                    # Hold a process handle before stopping, verify identity again.
                    $null=$proc.Handle
                    if($proc.StartTime -ne ([datetime]$p.CreationDate).ToLocalTime()){ 
                        if([math]::Abs(($proc.StartTime-([datetime]$p.CreationDate).ToLocalTime()).TotalSeconds) -gt 0.01){Write-Log 'OMITIDO: identidad no coincide.';continue}
                    }
                    Stop-Process -InputObject $proc -ErrorAction Stop -Confirm:$false
                    if($proc.WaitForExit(3000)){Write-Log "CERRADO Y VERIFICADO: $($p.Name) PID $($p.ProcessId)"}else{Write-Log "NO CONFIRMADO: PID $($p.ProcessId)"}
                    $proc.Dispose()
                }catch{Write-Log ("NO CERRADO: "+$_.Exception.Message)}
            }
        }else{Write-Log 'Operacion cancelada.'}
        Snapshot
        Write-Log 'Puede volver a analizar, abrir Administrador de tareas o salir.'
    }catch{Write-Log ("ERROR: "+$_.Exception.Message)}
}
Add-Button 'Administrador de tareas' 420 {Start-Process "$env:windir\System32\taskmgr.exe"}
Add-Button 'Salir' 620 {$f.Close()}
$f.Add_Shown({try{Snapshot;Write-Log 'Pulse Analizar u Optimizar seguro. No se inicia vigilancia permanente.'}catch{Write-Log $_.Exception.Message}})
[void]$f.ShowDialog()
$f.Dispose()
