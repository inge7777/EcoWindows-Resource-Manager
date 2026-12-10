# EcoClose Suite 0.4 - Windows Forms, no resident service.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference='Stop'
[Windows.Forms.Application]::EnableVisualStyles()
function Color($hex){[Drawing.ColorTranslator]::FromHtml($hex)}
$f=New-Object Windows.Forms.Form
$f.Text='ECOCLOSE SUITE 0.4 | Resource Manager'
$f.StartPosition='CenterScreen'
$f.ClientSize=New-Object Drawing.Size(1100,720)
$f.MinimumSize=New-Object Drawing.Size(900,550)
$f.AutoScroll=$true
$f.AutoScrollMinSize=New-Object Drawing.Size(1100,720)
$f.AutoScaleMode='Dpi'
$f.BackColor=Color '#071D2B'
$f.ForeColor=Color '#E4F4FC'
$f.Font=New-Object Drawing.Font('Segoe UI',10)
$iconPaths=@((Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\EcoClose.ico'),(Join-Path $PSScriptRoot 'EcoClose.ico'))
foreach($i in $iconPaths){if(Test-Path $i){$f.Icon=New-Object Drawing.Icon($i);break}}
function Panel($parent,$x,$y,$w,$h){
    $p=New-Object Windows.Forms.Panel
    $p.SetBounds($x,$y,$w,$h)
    $p.BackColor=Color '#102F42'
    $p.BorderStyle='FixedSingle'
    $parent.Controls.Add($p)
    $p
}
function Label($parent,$txt,$x,$y,$w,$h,$size=10,$hex='#E4F4FC',$bold=$false){
    $l=New-Object Windows.Forms.Label
    $l.SetBounds($x,$y,$w,$h)
    $l.Text=$txt
    $l.ForeColor=Color $hex
    $style=if($bold){[Drawing.FontStyle]::Bold}else{[Drawing.FontStyle]::Regular}
    $l.Font=New-Object Drawing.Font('Segoe UI',$size,$style)
    $parent.Controls.Add($l)
    $l
}
function Tile($parent,$caption,$x,$y,$w,$h,$value,$accent='#36E2EF'){
    $p=Panel $parent $x $y $w $h
    $null=Label $p $caption 12 6 ($w-24) 23 10 '#B9D5E5'
    Label $p $value 12 27 ($w-24) ($h-29) 19 $accent $true
}
$header=Panel $f 16 12 1068 136
$header.Anchor='Top, Left'
if($f.Icon){
    $pic=New-Object Windows.Forms.PictureBox
    $pic.SetBounds(12,12,92,92)
    $pic.Image=$f.Icon.ToBitmap()
    $pic.SizeMode='Zoom'
    $header.Controls.Add($pic)
}
$null=Label $header 'ECOCLOSE SUITE 0.4 | Control inteligente de recursos' 116 8 930 38 20 '#EAFBFF' $true
$ram=Tile $header 'RAM disponible' 116 54 220 70 '--'
$total=Tile $header 'Procesos activos' 348 54 220 70 '--'
$null=Tile $header 'Modo seguro' 580 54 220 70 'Activo' '#73EDAA'
$change=Tile $header 'Variacion de RAM' 812 54 240 70 '--' '#73EDAA'
$nav=Panel $f 16 158 1068 46
$nav.Anchor='Top, Left'
$main=Panel $f 16 216 710 382
$main.Anchor='Top, Left'
$null=Label $main 'Registro de analisis y optimizacion' 12 8 530 32 14 '#36E2EF' $true
$clock=Label $main '--:--:--' 590 12 100 24 10 '#B9D5E5'
$clock.Anchor='Top, Right'
$log=New-Object Windows.Forms.RichTextBox
$log.SetBounds(12,46,684,322)
$log.Anchor='Top, Bottom, Left, Right'
$log.ReadOnly=$true
$log.BackColor=Color '#091F30'
$log.ForeColor=Color '#E4F4FC'
$log.BorderStyle='None'
$log.Font=New-Object Drawing.Font('Segoe UI',10)
$main.Controls.Add($log)
$side=Panel $f 738 216 346 382
$side.Anchor='Top, Left'
$null=Label $side 'Resumen del analisis' 12 8 320 32 14 '#36E2EF' $true
$protected=Tile $side 'Ventanas detectadas protegidas' 12 48 320 70 '--'
$closedValue=Tile $side 'Procesos cerrados y verificados' 12 128 320 70 '0' '#73EDAA'
$pending=Tile $side 'Candidatos restantes' 12 208 320 70 '--'
$null=Label $side 'Sin vigilancia permanente. Los procesos no clasificados se conservan.' 16 294 310 66 11 '#B9D5E5'
$actions=Panel $f 16 610 1068 50
$actions.Anchor='Top, Left'
$footer=Label $f ('Proyecto de ingenier'+[char]237+'a de Olmer Geovanny Andrade C'+[char]225+'rdenas | Con apoyo de Fundaci'+[char]243+'n Ecopiensa Evolution') 18 674 1060 32 10 '#B9D5E5'
$footer.Anchor='Top, Left'
# Fit smaller displays without changing system resolution.
$area=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if($area.Width -lt 1120 -or $area.Height -lt 780){$f.WindowState='Maximized'}
function Write-Log([string]$s){$log.SelectionStart=$log.TextLength; $log.SelectionColor=if($s -match '^[A-Z ]{8,}|^---'){[Drawing.Color]::Cyan}else{[Drawing.Color]::WhiteSmoke}; $log.AppendText($s+[Environment]::NewLine); $log.ScrollToCaret()}
function Metrics {
    $os=Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{RAM=$os.FreePhysicalMemory/1MB; Count=@(Get-Process).Count}
}
function Snapshot {
    $m=Metrics
    $ram.Text=('{0:N2} GiB' -f $m.RAM); $total.Text=[string]$m.Count; $clock.Text=(Get-Date -Format 'HH:mm:ss')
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
    $protected.Text=[string]$windows.Count
    $pending.Text=[string]@(Candidates).Count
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
    $b.SetBounds($x,5,202,38)
    $b.FlatStyle='Flat'
    $b.FlatAppearance.BorderColor=Color '#28C6DC'
    $b.BackColor=Color '#10546A'
    if($caption -eq 'Optimizar seguro'){$b.BackColor=Color '#12654F'}
    $b.Add_Click($handler)
    $actions.Controls.Add($b)
}
Add-Button 'Analizar' 8 {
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
        $closedValue.Text=[string]$closed; $change.Text=('{0:+0.00;-0.00;0.00} GiB' -f ($after.RAM-$before.RAM)); Write-Log $result; Write-Log $delta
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
Add-Button 'Ver procesos' 432 {
    try {
        $log.Clear()
        Write-Log 'INVENTARIO DE PROCESOS | Solo lectura'
        foreach($p in @(Get-Process | Sort-Object ProcessName)){
            Write-Log ('{0,-34} PID {1,6} | RAM privada comprometida {2,8:N1} MiB' -f $p.ProcessName,$p.Id,($p.PrivateMemorySize64/1MB))
        }
    }catch{Write-Log $_.Exception.Message}
}
Add-Button 'Administrador de tareas' 644 {Start-Process "$env:windir\System32\taskmgr.exe"}
Add-Button 'Salir' 856 {$f.Close()}
# Navigation exposes only working actions; no dummy modules.
$navItems=@('Dashboard','EcoClose','EcoMonitor','EcoClean','Herramientas','Ajustes')
for($n=0;$n -lt $navItems.Count;$n++){
    $b=New-Object Windows.Forms.Button
    $b.Text=$navItems[$n]
    $b.SetBounds((8+$n*175),4,167,36)
    $b.FlatStyle='Flat'
    $b.BackColor=Color '#10394E'
    $b.Tag=$n
    $b.Add_Click({
        param($sender,$eventArgs)
        switch([int]$sender.Tag){
            0 { $actions.Controls[0].PerformClick() }
            1 { $log.Clear(); Write-Log 'EcoClose: cierre exclusivo mediante el lanzador Rust. Requiere configuracion individual; no se cierra cualquier aplicacion.'; Snapshot }
            2 { $log.Clear(); Snapshot; Write-Log 'EcoMonitor: mediciones bajo demanda.' }
            3 { $actions.Controls[1].PerformClick() }
            4 { $actions.Controls[2].PerformClick() }
            5 { $log.Clear(); Write-Log 'Modo seguro activo. Sin inicio automatico ni servicios residentes. No modifica bateria, controladores o seguridad.'; Write-Log ('Informes: '+(Join-Path $env:LOCALAPPDATA 'EcoClose\Logs')) }
        }
    })
    $nav.Controls.Add($b)
}
$f.Add_Shown({try{Snapshot;Write-Log 'Pulse Analizar u Optimizar seguro. No se inicia vigilancia permanente.'}catch{Write-Log $_.Exception.Message}})
[void]$f.ShowDialog()
$f.Dispose()
