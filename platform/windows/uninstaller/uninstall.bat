@echo off
REM uninstall.bat - klik dua kali, hapus semua jejak MinerHost.exe
REM Minta admin otomatis karena registry dan Defender butuh hak admin.

net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Meminta hak administrator...
    powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"

echo.
echo Menjalankan uninstaller...
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall_all.ps1"

exit