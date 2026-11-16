# ============================================================================
# Acornsoft THE SENTINEL (1986 BBC Micro Model B) — Windows PowerShell Installer
# Creates the .venv virtual environment, installs pygame-ce, and creates a
# Desktop shortcut with the Hi-Res 3D Sentinel icon (AppIcon.ico).
# ============================================================================
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

if (-not (Test-Path "$ProjectRoot\.venv\Scripts\python.exe")) {
    Write-Host "Creating Python virtual environment (.venv) and installing pygame-ce..." -ForegroundColor Cyan
    python -m venv "$ProjectRoot\.venv"
    & "$ProjectRoot\.venv\Scripts\python.exe" -m pip install --upgrade pip
    & "$ProjectRoot\.venv\Scripts\python.exe" -m pip install -r "$ProjectRoot\PYTHON\requirements.txt"
}

try {
    $DesktopDir = [Environment]::GetFolderPath("Desktop")
    $ShortcutPath = Join-Path $DesktopDir "Acornsoft THE SENTINEL.lnk"
    $WshShell = New-Object -ComObject WScript.Shell
    $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
    $Shortcut.TargetPath = "$ProjectRoot\Launch_Sentinel.bat"
    $Shortcut.WorkingDirectory = $ProjectRoot
    $Shortcut.IconLocation = "$ProjectRoot\PYTHON\sentinel\AppIcon.ico"
    $Shortcut.Description = "Acornsoft THE SENTINEL (1986 BBC Micro Model B) - Hi-Res 3D Edition"
    $Shortcut.Save()
    Write-Host "Created Desktop shortcut: $ShortcutPath" -ForegroundColor Green
} catch {
    Write-Host "Note: Could not create Desktop shortcut automatically." -ForegroundColor Yellow
}

Write-Host "Launching Acornsoft THE SENTINEL..." -ForegroundColor Cyan
Start-Process "$ProjectRoot\Launch_Sentinel.bat"
