# EcoClose UI - on demand, no resident monitor.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference='Stop'
[Windows.Forms.Application]::EnableVisualStyles()
$f=New-Object Windows.Forms.Form
$f.Text='EcoClose 0.2 | Resource Manager'
$f.Size=New-Object Drawing.Size(850,590)
$f.MinimumSize=$f.Size
$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(22,32,46)
$f.ForeColor=[Drawing.Color]::White
$f.Font=New-Object Drawing.Font('Segoe UI',10)
$icon=Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\EcoClose.ico'
if(Test-Path $icon){$f.Icon=New-Object Drawing.Icon($icon)}
$title=New-Object Windows.Forms.Label
$title.Text='ECOCLOSE 0.2 | Control seguro de recursos'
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
function Metrics {
    $os=Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{RAM=$os.FreePhysicalMemory/1MB; Count=@(Get-Process).Count}
}
function Snapshot {
    $m=Metrics
    $summary.Text=('RAM disponible: {0:N2} GiB   |   Procesos: {1}' -f $m.RAM,$m.Count)
    $all=@(Get-Process)
    $session=(Get-Process -Id $PID).SessionId
    $systemNames=@('ApplicationFrameHost','explorer','TextInputHost','StartMenuExperienceHost','ShellExperienceHost','SearchApp','SearchHost','RuntimeBroker','dwm','SystemSettings','Taskmgr','SecurityHealthSystray')
    $windows=@($all | Where-Object {$_.SessionId -eq $session -and $_.MainWindowHandle -ne 0 -and $_.Id -ne $PID})
    Write-Log ('--- '+(Get-Date -Format 'HH:mm:ss')+' ---')
    Write-Log 'APLICACIONES CON VENTANA DETECTADA (incluye minimizadas; protegidas)'
    foreach($g in @($windows | Where-Object {$_.ProcessName -notin $systemNames} | Group-Object ProcessName)){
        $count=@($all | Where-Object {$_.SessionId -eq $session -and $_.ProcessName -eq $g.Name}).Count
        Write-Log ("  {0}: {1} procesos del mismo nombre (no todos son necesariamente hijos)" -f $g.Name,$count)
    }
    Write-Log ''
    Write-Log 'COMPONENTES DE WINDOWS CON VENTANA (protegidos)'
    foreach($p in @($windows | Where-Object {$_.ProcessName -in $systemNames})){Write-Log ("  {0} | PID {1}" -f $p.ProcessName,$p.Id)}
    Write-Log ''
    Write-Log 'OTROS PROCESOS: sin clasificar; protegidos por defecto.'
    Write-Log 'No tener ventana no demuestra que un proceso este abandonado.'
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
        $log.Clear(); $before=Metrics; $closed=0; $failed=0; Snapshot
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
                    if($proc.WaitForExit(3000)){ $closed++; Write-Log "CERRADO Y VERIFICADO: $($p.Name) PID $($p.ProcessId)"}else{$failed++; Write-Log "NO CONFIRMADO: PID $($p.ProcessId)"}
                    $proc.Dispose()
                }catch{$failed++; Write-Log ("NO CERRADO: "+$_.Exception.Message)}
            }
        }else{Write-Log 'Operacion cancelada.'}
        $after=Metrics
        Snapshot
        $remaining=@(Candidates).Count
        $result=("Cierres confirmados: {0} | Fallos: {1} | Candidatos restantes: {2}" -f $closed,$failed,$remaining)
        $delta=("RAM antes: {0:N2} GiB | despues: {1:N2} GiB | diferencia: {2:+0.00;-0.00;0.00} GiB" -f $before.RAM,$after.RAM,($after.RAM-$before.RAM))
        Write-Log $result; Write-Log $delta
        Write-Log ("Procesos antes: {0} | despues: {1}" -f $before.Count,$after.Count)
        Write-Log 'Las diferencias incluyen actividad concurrente de Windows.'
        try {
            $dir=Join-Path $env:LOCALAPPDATA 'EcoClose\Logs'
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $file=Join-Path $dir ("EcoClose_"+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')+".txt")
            $log.Text | Set-Content -LiteralPath $file -Encoding UTF8
            Write-Log ("Informe local: "+$file)
        } catch {Write-Log ("No se pudo guardar informe: "+$_.Exception.Message)}
        if([Windows.Forms.MessageBox]::Show("$result`n$delta`nDesea realizar otra operacion?","EcoClose - Resultado",'YesNo','Information') -eq 'No'){$f.Close()}
    }catch{Write-Log ("ERROR: "+$_.Exception.Message)}
}
Add-Button 'Administrador de tareas' 420 {Start-Process "$env:windir\System32\taskmgr.exe"}
Add-Button 'Salir' 620 {$f.Close()}
$f.Add_Shown({try{Snapshot;Write-Log 'Pulse Analizar u Optimizar seguro. No se inicia vigilancia permanente.'}catch{Write-Log $_.Exception.Message}})
[void]$f.ShowDialog()
$f.Dispose()
