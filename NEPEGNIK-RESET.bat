@echo off
chcp 65001 > nul
:: NEPEGNIK VERSION - emergency reset.
:: Stops the bypass, removes the NEPEGNIK block from the hosts file, flushes DNS.
:: Use it when the internet stops working after starting a strategy.

net session >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

cd /d "%~dp0"
echo [1/3] Stopping winws2.exe and the WinDivert driver...
taskkill /IM winws2.exe /F >nul 2>&1
net stop "WinDivert" >nul 2>&1
echo [2/3] Removing the NEPEGNIK block from the hosts file...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0utils\nepegnik-hosts.ps1" -Mode remove
echo [3/3] Flushing the DNS cache...
ipconfig /flushdns >nul
echo.
echo Done. If you installed a Windows service, remove it in NEPEGNIK.bat, item 2.
echo To keep using the bypass without hosts changes, switch the hosts option off in item 15.
pause
