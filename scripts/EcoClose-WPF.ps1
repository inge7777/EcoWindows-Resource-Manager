# WPF dashboard. All operations on demand, no resident monitor.
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$ErrorActionPreference='Stop'
try {
$xaml=Join-Path $PSScriptRoot 'EcoClose-Suite.xaml'
$reader=New-Object System.Xml.XmlNodeReader ([xml](Get-Content -LiteralPath $xaml -Raw -Encoding UTF8))
try {$w=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Close()}
$names='Ram','Total','Delta','Clock','Protected','Closed','Pending','MemoryGauge','Percent','Log','Sweep','BrandImage','BrandFallback','Dashboard','CloseModule','Monitor','Clean','Tools','Settings','Analyze','Optimize','Processes','TaskManager','Exit','MotionToggle','MinimizeWindow','MaximizeWindow','CloseWindow','WaveMotion','FooterMotion','GaugeNeedle'
foreach($n in $names){Set-Variable -Name $n -Value $w.FindName($n)}
# Decode PNG directly rather than Icon.ToBitmap, which corrupted the previous logo.
$root=Split-Path -Parent $PSScriptRoot
foreach($path in @((Join-Path $root 'assets\EcoClose.png'),(Join-Path $PSScriptRoot 'EcoClose.png'))){
    if(Test-Path -LiteralPath $path){
        try{
            $b=New-Object Windows.Media.Imaging.BitmapImage
            $b.BeginInit();$b.CacheOption='OnLoad';$b.UriSource=[uri]$path;$b.EndInit();$b.Freeze()
            $BrandImage.Source=$b;$BrandFallback.Visibility='Collapsed';$w.Icon=$b;break
        }catch{}
    }
}
$w.MaxWidth=[Windows.SystemParameters]::WorkArea.Width
$w.MaxHeight=[Windows.SystemParameters]::WorkArea.Height
$w.Width=[math]::Min($w.Width,$w.MaxWidth)
$w.Height=[math]::Min($w.Height,$w.MaxHeight)
function Write-Log([string]$message,[string]$color='#E5F3FF'){
    if($message -match '^CERRADO Y VERIFICADO'){$message=([char]0x2713)+'  '+$message;$color='#62F293'}
    elseif($message -match '^OMITIDO|Cierre no confirmado|Operacion cancelada'){$message=([char]0x26A0)+'  '+$message;$color='#FFD28A'}
    $p=New-Object Windows.Documents.Paragraph
    $p.Margin=New-Object Windows.Thickness(0,2,0,2)
    $run=New-Object Windows.Documents.Run($message)
    $run.Foreground=[Windows.Media.BrushConverter]::new().ConvertFromString($color)
    if($color -eq '#29F0F4'){$run.FontSize=16;$run.FontWeight=[Windows.FontWeights]::SemiBold;$p.Margin=New-Object Windows.Thickness(0,8,0,4)}
    $p.Inlines.Add($run);$Log.Document.Blocks.Add($p);$Log.ScrollToEnd()
}
function Metrics{
    $os=Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{RAM=$os.FreePhysicalMemory/1MB;Count=@(Get-Process).Count;Percent=100*$os.FreePhysicalMemory/$os.TotalVisibleMemorySize}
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

function Snapshot{
    $m=Metrics
    $Ram.Text=('{0:N2} GiB' -f $m.RAM);$Total.Text=[string]$m.Count
    $Clock.Text=Get-Date -Format HH:mm:ss
    $target=[math]::Max(0,[math]::Min(100,$m.Percent))
    $old=$MemoryGauge.Value
    $angle=$GaugeNeedle.Angle
    $MemoryGauge.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty,$null)
    $GaugeNeedle.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty,$null)
    $MemoryGauge.Value=$target
    $GaugeNeedle.Angle=-90+1.8*$target
    if($script:motionEnabled -and $w.IsActive){
        $ramp=New-Object Windows.Media.Animation.DoubleAnimation
        $ramp.From=$old;$ramp.To=$target
        $ramp.Duration=[Windows.Duration]::new([TimeSpan]::FromMilliseconds(550))
        $ramp.FillBehavior='Stop'
        $MemoryGauge.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty,$ramp)
        $needle=New-Object Windows.Media.Animation.DoubleAnimation
        $needle.From=$angle;$needle.To=$GaugeNeedle.Angle
        $needle.Duration=$ramp.Duration;$needle.FillBehavior='Stop'
        $GaugeNeedle.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty,$needle)
    }
    $Percent.Text=('{0:N1}% disponible' -f $m.Percent)
    $all=@(Get-Process)
    $session=(Get-Process -Id $PID).SessionId
    $sys=@('ApplicationFrameHost','explorer','TextInputHost','StartMenuExperienceHost','ShellExperienceHost','SearchApp','SearchHost','RuntimeBroker','dwm','SystemSettings','Taskmgr','SecurityHealthSystray')
    $windows=@($all|Where-Object {$_.SessionId -eq $session -and $_.MainWindowHandle -ne 0 -and $_.Id -ne $PID})
    $Protected.Text=[string]$windows.Count
    $c=@(Candidates);$Pending.Text=[string]$c.Count
    Write-Log 'APLICACIONES ABIERTAS PROTEGIDAS' '#29F0F4'
    foreach($g in @($windows|Where-Object {$_.ProcessName -notin $sys}|Group-Object ProcessName)){
        $count=@($all|Where-Object {$_.SessionId -eq $session -and $_.ProcessName -eq $g.Name}).Count
        Write-Log ("  {0}: {1} procesos del mismo nombre" -f $g.Name,$count)
    }
    Write-Log 'COMPONENTES DE WINDOWS PROTEGIDOS' '#29F0F4'
    foreach($p in @($windows|Where-Object {$_.ProcessName -in $sys})){Write-Log ("  {0} | PID {1}" -f $p.ProcessName,$p.Id)}
    Write-Log 'CANDIDATOS A LIMPIEZA' '#29F0F4'
    foreach($p in $c){Write-Log ("  {0} | PID {1}" -f $p.Name,$p.ProcessId)}
    if(!$c.Count){Write-Log '  Ningun candidato compatible.'}
    Write-Log 'Los procesos sin clasificar se conservan; no tener ventana no implica estar abandonado.' '#9BB9CD'
}
function AnalyzeNow{
    $Log.Document.Blocks.Clear();Snapshot
}
function OptimizeNow{
    $Log.Document.Blocks.Clear();$before=Metrics;$count=0;$failed=0
    $c=@(Candidates)
    if($c.Count -and [Windows.MessageBox]::Show($w,"Cerrar $($c.Count) agentes residuales identificados de Brave?","EcoClose",'YesNo','Question') -eq 'Yes'){
        foreach($p in $c){
            $proc=$null
            try{
                $again=@(Candidates|Where-Object {$_.ProcessId -eq $p.ProcessId -and $_.CreationDate -eq $p.CreationDate -and $_.ExecutablePath -eq $p.ExecutablePath})
                if($again.Count -ne 1){Write-Log "OMITIDO: PID $($p.ProcessId) cambio.";continue}
                $proc=Get-Process -Id $p.ProcessId -ErrorAction Stop
                $null=$proc.Handle
                if([math]::Abs(($proc.StartTime-([datetime]$p.CreationDate).ToLocalTime()).TotalSeconds) -gt .01){Write-Log 'OMITIDO: identidad no coincide.';continue}
                $proc.Kill()
                if($proc.WaitForExit(3000)){$count++;Write-Log "CERRADO Y VERIFICADO: $($p.Name) PID $($p.ProcessId)" '#62F293'}else{$failed++;Write-Log 'Cierre no confirmado.'}
            }catch{$failed++;Write-Log $_.Exception.Message '#FFB0A5'}finally{if($proc){$proc.Dispose()}}
        }
    }elseif($c.Count){Write-Log 'Operacion cancelada.'}else{Write-Log 'Sin candidatos compatibles. No se cerro ningun proceso.'}
    $after=Metrics
    $Closed.Text=[string]$count
    $Delta.Text=('{0:+0.00;-0.00;0.00} GiB' -f ($after.RAM-$before.RAM))
    Snapshot
    $result="Cierres confirmados: $count | Fallos: $failed | Candidatos restantes: $($Pending.Text)"
    Write-Log 'RESULTADOS DE OPTIMIZACION' '#29F0F4'
    Write-Log $result
    Write-Log ("RAM antes: {0:N2} | despues: {1:N2} GiB. Diferencia global, no ahorro atribuido." -f $before.RAM,$after.RAM)
    Write-Log ("Procesos antes: {0} | despues: {1}" -f $before.Count,$after.Count)
    try{
        $dir=Join-Path $env:LOCALAPPDATA 'EcoClose\Logs'
        New-Item -ItemType Directory $dir -Force|Out-Null
        $file=Join-Path $dir ("EcoClose_"+(Get-Date -Format yyyyMMdd_HHmmss_fff)+".txt")
        $range=New-Object Windows.Documents.TextRange($Log.Document.ContentStart,$Log.Document.ContentEnd)
        $range.Text|Set-Content -LiteralPath $file -Encoding UTF8
        Write-Log "Informe: $file"
    }catch{Write-Log $_.Exception.Message}
    if([Windows.MessageBox]::Show($w,"$result`nDesea realizar otra operacion?","EcoClose - Resultado",'YesNo','Information') -eq 'No'){$script:busy=$false;$w.Close()}
}
function Inventory{
    $Log.Document.Blocks.Clear();Write-Log 'INVENTARIO DE PROCESOS | SOLO LECTURA' '#29F0F4'
    foreach($p in @(Get-Process|Sort-Object ProcessName)){Write-Log ('{0} | PID {1} | Privada comprometida {2:N1} MiB' -f $p.ProcessName,$p.Id,($p.PrivateMemorySize64/1MB))}
}
# Brief rendered sweep before each synchronous operation, no repeating timer.
$script:busy=$false
$script:pendingAction=$null
$script:sweepTimer=New-Object Windows.Threading.DispatcherTimer
$script:sweepTimer.Interval=[TimeSpan]::FromMilliseconds(350)
$script:sweepTimer.Add_Tick({
    $script:sweepTimer.Stop()
    try{& $script:pendingAction}catch{Write-Log $_.Exception.Message '#FFB0A5'}
    finally{$Sweep.IsIndeterminate=$false;$Sweep.Value=0;$script:busy=$false;$script:pendingAction=$null}
})
function Run-Action([scriptblock]$action){
    if($script:busy){return}
    $script:busy=$true
    $script:pendingAction=$action
    $Sweep.IsIndeterminate=$true
    if(!$script:motionEnabled){$script:sweepTimer.Interval=[TimeSpan]::FromMilliseconds(1);$Sweep.IsIndeterminate=$false}else{$script:sweepTimer.Interval=[TimeSpan]::FromMilliseconds(350)}
    $script:sweepTimer.Start()
}
function Select-Module($selected){
    foreach($b in @($Dashboard,$CloseModule,$Monitor,$Clean,$Tools,$Settings)){
        $b.Background=$w.FindResource('ButtonBrush')
    }
    $selected.Background=$w.FindResource('Primary')
}
$Analyze.Add_Click({Select-Module $Dashboard;Run-Action {AnalyzeNow}})
$Dashboard.Add_Click({if(!$script:busy){Select-Module $Dashboard;Run-Action {AnalyzeNow}}})
$Optimize.Add_Click({Run-Action {OptimizeNow}})
$Clean.Add_Click({if(!$script:busy){Select-Module $Clean;Run-Action {OptimizeNow}}})
$Processes.Add_Click({Run-Action {Inventory}})
$Tools.Add_Click({if(!$script:busy){Select-Module $Tools;Run-Action {Inventory}}})
$Monitor.Add_Click({if(!$script:busy){Select-Module $Monitor;Run-Action {AnalyzeNow}}})
$CloseModule.Add_Click({if($script:busy){return};Select-Module $CloseModule;$Log.Document.Blocks.Clear();Write-Log 'EcoClose: lanzador Rust exclusivo, configuracion individual. No es un terminador global.';Snapshot})
$Settings.Add_Click({if($script:busy){return};Select-Module $Settings;$Log.Document.Blocks.Clear();Write-Log 'Modo seguro. Sin servicios residentes ni inicio automatico. No modifica bateria ni seguridad.';Write-Log ('Informes: '+(Join-Path $env:LOCALAPPDATA 'EcoClose\Logs'))})
$TaskManager.Add_Click({Start-Process "$env:windir\System32\taskmgr.exe"})
$Exit.Add_Click({if(!$script:busy){$w.Close()}})
$w.Add_Closing({param($sender,$e) if($script:busy){$e.Cancel=$true}})
# EcoDesign Motion: compositor animation only while the window is active.
$script:motionEnabled=[Windows.SystemParameters]::ClientAreaAnimation
function Update-Motion {
    $running=$script:motionEnabled -and $w.IsActive -and $w.WindowState -ne 'Minimized'
    foreach($t in @($WaveMotion,$FooterMotion)){$t.BeginAnimation([Windows.Media.TranslateTransform]::XProperty,$null);$t.X=-1}
    if($running){
        $anim=New-Object Windows.Media.Animation.DoubleAnimation
        $anim.From=-1; $anim.To=1
        $anim.Duration=[Windows.Duration]::new([TimeSpan]::FromSeconds(5))
        $anim.RepeatBehavior=[Windows.Media.Animation.RepeatBehavior]::Forever
        $anim.AutoReverse=$true
        [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($anim,24)
        $WaveMotion.BeginAnimation([Windows.Media.TranslateTransform]::XProperty,$anim)
        $footerAnim=$anim.Clone()
        $footerAnim.From=1;$footerAnim.To=-1
        $footerAnim.Duration=[Windows.Duration]::new([TimeSpan]::FromSeconds(7))
        $FooterMotion.BeginAnimation([Windows.Media.TranslateTransform]::XProperty,$footerAnim)
    }
    $MotionToggle.Content=if($script:motionEnabled){'Movimiento: SI'}else{'Movimiento: NO'}
}
$MotionToggle.Add_Click({$script:motionEnabled=-not $script:motionEnabled;Update-Motion})
$MinimizeWindow.Add_Click({[Windows.SystemCommands]::MinimizeWindow($w)})
$MaximizeWindow.Add_Click({if($w.WindowState -eq 'Maximized'){[Windows.SystemCommands]::RestoreWindow($w)}else{[Windows.SystemCommands]::MaximizeWindow($w)}})
$CloseWindow.Add_Click({if(!$script:busy){$w.Close()}})
$w.Add_Activated({Update-Motion})
$w.Add_Deactivated({Update-Motion})
$w.Add_StateChanged({Update-Motion})
$w.Add_Closed({foreach($t in @($WaveMotion,$FooterMotion)){$t.BeginAnimation([Windows.Media.TranslateTransform]::XProperty,$null)};$script:sweepTimer.Stop()})
$w.Add_ContentRendered({
    Update-Motion
    if($script:motionEnabled){
        $fade=New-Object Windows.Media.Animation.DoubleAnimation
        $fade.From=.65;$fade.To=1
        $fade.Duration=[Windows.Duration]::new([TimeSpan]::FromMilliseconds(300))
        $fade.FillBehavior='Stop'
        $w.BeginAnimation([Windows.UIElement]::OpacityProperty,$fade)
    }
    Run-Action {AnalyzeNow}
})
[void]$w.ShowDialog()
}catch{[void][Windows.MessageBox]::Show($_.Exception.Message,'EcoClose - Error');exit 1}
