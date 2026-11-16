@echo off
REM ============================================================================
REM Acornsoft THE SENTINEL (1986 BBC Micro Model B) — Windows Launcher
REM Double-click to launch in Windows 10 / 11 (auto-configures .venv if needed)
REM ============================================================================
setlocal
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    echo Creating Python virtual environment and installing pygame-ce...
    python -m venv .venv
    ".venv\Scripts\python.exe" -m pip install --upgrade pip
    ".venv\Scripts\python.exe" -m pip install pygame-ce
)

if exist ".venv\Scripts\pythonw.exe" (
    start "" ".venv\Scripts\pythonw.exe" "PYTHON\main.py" %*
) else (
    ".venv\Scripts\python.exe" "PYTHON\main.py" %*
)
