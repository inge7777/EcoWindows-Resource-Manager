# ECOWindows Performance 0.3.0
## Install on a normal Windows x64 user account
1. Open the successful workflow run for this branch, confirm its commit, and download the artifact named ECOWindows-Performance-v0.3.0-win-x64 (sign in to GitHub if required). This is not a signed release; do not download a substitute from another site.
2. Extract the ZIP in a new directory. In normal PowerShell, change into the extracted folder.
3. Run .\Install-EcoPerformance.ps1 -Action Plan, review the file list and destination; install only with -Action Install -ExpectedCommit followed by the exact commit from the trusted run. Optionally add -Module Monitor or -Module Search.
4. Run -Action Verify to confirm the installed files match the manifest. See README.txt for running diagnostics and recovery.
5. No dependencies installed on the target PC. The previous versions remain untouched. The package has no upstream WinRust binaries and does not claim MFT performance.
## Security and test scope
Integrity hashes detect tampering relative to a trusted manifest, not reputation or independent signing. Verify source/run, retain Defender, do not bypass script policy. CI tests native builds, rejects a modified file, installs both modules on an isolated Windows runner, invokes the tools and recovers. Real Dell system testing is still required. The package is an Actions artifact with finite retention, not an evergreen release. Do not install an expired or unverified substitute.
## Resource monitoring
EcoDiagnostics samples CPU time over a short interval, normalizes by the logical processor count, and lists highest accessible CPU/working-set processes. GPU utilization is optional and per engine, not global. No automatic tuning, process suspension, hooks, kernel modifications or changes to energy settings. Run before/after under equal workload. Use game-native FPS data independently.

## Shell migration readiness
The portable package has a no-dependency native Win32 shell/tray observer, with bounded samples, and a PowerShell read-only registry/process snapshot. The candidate replacement needs real Dell validation and a separate authorized activation. The optional CI laboratory builds pinned ReShell and rs-shell separately and records hashes; no upstream binaries are delivered in this package. No guard is disabled.
