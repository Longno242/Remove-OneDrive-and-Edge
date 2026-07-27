# Legacy entry point — launches the modern Windows Declutter GUI.
# Prefer: Run-Declutter.bat  or  WindowsDeclutter.ps1

$gui = Join-Path $PSScriptRoot 'WindowsDeclutter.ps1'
if (-not (Test-Path $gui)) {
    Write-Host "WindowsDeclutter.ps1 not found next to this script." -ForegroundColor Red
    exit 1
}
& $gui
