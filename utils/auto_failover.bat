@echo off
chcp 437 > nul
setlocal EnableDelayedExpansion
title ZAPRET - Auto-Failover Watchdog

:: Check admin rights (required to start/stop winws.exe and WinDivert)
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [!] Requesting administrator privileges...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "ROOT_DIR=%~dp0.."
cd /d "%ROOT_DIR%"

:: Ordered list of fallback strategies to cycle through
set "STRATEGIES="general.bat" "general (ALT).bat" "general (ALT2).bat" "general (ALT3).bat" "general (ALT4).bat" "general (ALT5).bat" "general (ALT6).bat" "general (ALT7).bat" "general (ALT10).bat" "general (ALT11).bat" "general (FAKE TLS AUTO).bat" "general (FAKE TLS AUTO ALT).bat" "general (SIMPLE FAKE).bat""

:: Watchdog settings
set "CHECK_INTERVAL=30"
set "MAX_FAILS=2"
set "TEST_URL=https://youtube.com"
set "BASE_NET_IP=1.1.1.1"

:: Build list of actually existing strategy files
set /a total=0
for %%S in (%STRATEGIES%) do (
    if exist "%%~S" (
        set /a total+=1
        set "strat[!total!]=%%~S"
    )
)

if %total% equ 0 (
    echo [ERROR] No general*.bat strategy files found in "%ROOT_DIR%".
    pause
    exit /b 1
)

set /a current_idx=1
set /a fail_count=0

echo ========================================================
echo   ZAPRET AUTO-FAILOVER WATCHDOG
echo ========================================================
echo   Loaded strategies : %total%
echo   Check interval    : %CHECK_INTERVAL%s (switch after %MAX_FAILS% fails)
echo   Target probe      : %TEST_URL%
echo ========================================================
echo.

call :start_strategy %current_idx%

:watch_loop
timeout /t %CHECK_INTERVAL% /nobreak > nul

:: 1. Verify base internet connectivity first
ping -n 1 -w 2000 %BASE_NET_IP% > nul 2>&1
if %errorlevel% neq 0 (
    echo [%time:~0,8%] [WARN] Base network unreachable (%BASE_NET_IP%). Waiting...
    goto watch_loop
)

:: 2. Probe target URL via curl
set "http_code=000"
for /f "delims=" %%C in ('curl.exe -I -s -o nul -w "%%{http_code}" --connect-timeout 5 --max-time 8 "%TEST_URL%" 2^>nul') do set "http_code=%%C"

if not "!http_code!"=="000" (
    if !fail_count! gtr 0 (
        echo [%time:~0,8%] [OK] Connection recovered (HTTP !http_code!) on "!strat[%current_idx%]!".
    )
    set /a fail_count=0
    goto watch_loop
)

set /a fail_count+=1
echo [%time:~0,8%] [!] Probe failed (!fail_count!/%MAX_FAILS%) on "!strat[%current_idx%]!".

if !fail_count! lss %MAX_FAILS% goto watch_loop

:: Switch to next strategy
set /a fail_count=0
set /a current_idx+=1
if !current_idx! gtr %total% set /a current_idx=1

echo [%time:~0,8%] [SWITCH] Failover triggered -> switching to "!strat[%current_idx%]!"...
call :start_strategy %current_idx%
goto watch_loop

:start_strategy
set "target_bat=!strat[%~1]!"
taskkill /F /IM winws.exe > nul 2>&1
timeout /t 1 /nobreak > nul
echo [%time:~0,8%] [START] Launching "%target_bat%"...
start "" /min cmd /c ""%target_bat%""
timeout /t 3 /nobreak > nul
exit /b
