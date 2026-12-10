# Default launcher for EcoClose Suite 0.5.
# Legacy Windows Forms UI remains available in EcoClose-Legacy.ps1.
$ErrorActionPreference='Stop'
& (Join-Path $PSScriptRoot 'EcoClose-WPF.ps1')
