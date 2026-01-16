# Disable-OneDrive.ps1
# Stops OneDrive from hijacking Desktop, Documents, and Pictures

Write-Host "Stopping OneDrive..." -ForegroundColor Cyan
taskkill /f /im OneDrive.exe 2>$null

Write-Host "Disabling OneDrive startup..." -ForegroundColor Cyan
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" ` /v OneDrive /t REG_SZ /d "" /f | Out-Null

$user = $env:USERNAME
$oneDrivePath = "C:\Users\$user\OneDrive"
$localPath = "C:\Users\$user"

$folders = @("Desktop", "Documents", "Pictures")

foreach ($folder in $folders) {
    $odFolder = Join-Path $oneDrivePath $folder
    $localFolder = Join-Path $localPath $folder

    if (Test-Path $odFolder) { Write-Host "Restoring $folder to local storage..." -ForegroundColor Yellow
        if (!(Test-Path $localFolder)) { New-Item -ItemType Directory -Path $localFolder | Out-Null}
        Move-Item -Path "$odFolder\*" -Destination $localFolder ` -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "Fixing folder registry locations..." -ForegroundColor Cyan
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" ` /v Desktop /t REG_EXPAND_SZ /d "%USERPROFILE%\Desktop" /f | Out-Null
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" ` /v Personal /t REG_EXPAND_SZ /d "%USERPROFILE%\Documents" /f | Out-Null
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" ` /v "My Pictures" /t REG_EXPAND_SZ /d "%USERPROFILE%\Pictures" /f | Out-Null

Write-Host "Done. Restart File Explorer or reboot for full effect." -ForegroundColor Green
