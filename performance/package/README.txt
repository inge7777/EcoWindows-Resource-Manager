ECOWindows Performance 0.3.0 - Windows x64
Portable package built by GitHub Actions. No Git, Cargo or administrator needed on the destination.
Verify the GitHub Actions run and source commit before extracting and running.
PowerShell normal, in the extracted folder:
  .\Install-EcoPerformance.ps1 -Action Plan
  .\Install-EcoPerformance.ps1 -Action Install -ExpectedCommit <40-char SHA from the run>
  .\Install-EcoPerformance.ps1 -Action Verify
  $p = Join-Path $env:LOCALAPPDATA 'ECOWindowsPerformance\v0.3.0'
  & (Join-Path $p 'ResourceManager.exe')
  & (Join-Path $p 'EcoDiagnostics.ps1') -Scenario Idle -Save
  & (Join-Path $p 'eco-search.exe') 'D:\Proyectos' 'dxf'
  .\Install-EcoPerformance.ps1 -Action Recover
Use an existing search folder. Close own tools before recovery. This moves only v0.3.0 to a recovery folder.
The executable files are unsigned. SHA-256 detects mismatch against the downloaded manifest; it cannot prove provenance independently.
Do not bypass Defender, SmartScreen or script policy. Check trust with your administrator if blocked.
No replacement shell, drivers, registry changes, auto-start, process killing, game hooks or WinRust installer.
The experimental MFT and upstream task-manager modules remain staged only; EcoSearch is scoped filesystem search.
Diagnostics shows per-process normalized CPU, working set, and optional per-engine GPU counters, not FPS.

  & (Join-Path $p 'EcoShellReadiness.ps1') -Samples 3 -Save
This captures the existing shell configuration and observes the actual shell/tray without changing it. Report stays local. No upstream binaries included.
