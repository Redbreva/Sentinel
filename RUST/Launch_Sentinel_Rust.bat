@echo off
setlocal
cd /d "%~dp0"
if exist "target\release\bbc_sentinel.exe" (
    start "" "target\release\bbc_sentinel.exe" %*
) else (
    cargo run --release
)
