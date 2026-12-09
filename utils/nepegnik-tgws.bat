@echo off
setlocal EnableExtensions
:: NEPEGNIK VERSION - launcher for tg-ws-proxy (https://github.com/Flowseal/tg-ws-proxy)
::
:: Usage: nepegnik-tgws.bat [auto^|start^|setup^|check]
::   auto  - start the tray app if it is ready and not running yet (quiet otherwise)
::   start - start the tray app and report problems
::   setup - prepare the app (Python environment, unless the exe is present), start it, then check the WS path
::   check - check the Telegram WebSocket path (nepegnik-tgws-check.ps1)
::
:: If TgWsProxy_windows.exe (official build, shipped in the tg-ws-proxy folder) is present,
:: it is used instead of the Python sources and no Python is needed.

set "MODE=%~1"
if "%MODE%"=="" set "MODE=start"

set "TGWS_DIR=%~dp0..\tg-ws-proxy"
for %%I in ("%TGWS_DIR%") do set "TGWS_DIR=%%~fI"
set "VENV_DIR=%TGWS_DIR%\.venv"
set "VENV_PY=%VENV_DIR%\Scripts\python.exe"
set "VENV_PYW=%VENV_DIR%\Scripts\pythonw.exe"
set "READY_FLAG=%VENV_DIR%\.nepegnik-ready"
set "OFFICIAL_EXE=%TGWS_DIR%\TgWsProxy_windows.exe"
set "RUNNING_PS=%~dp0nepegnik-tgws-running.ps1"
set "CHECK_PS=%~dp0nepegnik-tgws-check.ps1"
set "SETUP_TRIED_FLAG=%~dp0nepegnik_tgws.setup-tried"

if not exist "%TGWS_DIR%\windows.py" (
    echo [TG WS] The tg-ws-proxy folder was not found next to this script.
    exit /b 1
)

if /i "%MODE%"=="auto" goto mode_auto
if /i "%MODE%"=="start" goto mode_start
if /i "%MODE%"=="setup" goto mode_setup
if /i "%MODE%"=="check" goto mode_check
echo Usage: nepegnik-tgws.bat [auto^|start^|setup^|check]
exit /b 1


:mode_auto
call :is_running
if not errorlevel 1 (
    echo [TG WS] Telegram WS proxy is already running.
    exit /b 0
)
call :is_ready
if errorlevel 1 goto auto_not_ready
goto launch


:auto_not_ready
if exist "%SETUP_TRIED_FLAG%" (
    echo [TG WS] Not set up yet. Open the NEPEGNIK menu, item "Telegram WS Proxy", and choose "Set up and start".
    exit /b 0
)
echo [TG WS] First start: the setup opens in a separate window.
echo tried>"%SETUP_TRIED_FLAG%"
start "NEPEGNIK Telegram WS proxy setup" cmd /c ""%~f0" setup & pause"
exit /b 0


:mode_start
call :is_running
if not errorlevel 1 (
    echo [TG WS] Telegram WS proxy is already running. Look for its icon in the system tray.
    exit /b 0
)
call :is_ready
if errorlevel 1 (
    echo [TG WS] Not set up yet. Run the setup first.
    exit /b 1
)
goto launch


:mode_setup
call :is_running
if not errorlevel 1 (
    echo [TG WS] Telegram WS proxy is already running. Look for its icon in the system tray.
    exit /b 0
)
if exist "%OFFICIAL_EXE%" goto setup_launch

echo [TG WS] Looking for Python 3.8 or newer...
call :find_python
if errorlevel 1 (
    echo [TG WS] Python 3.8 or newer was not found.
    echo         Install it from https://www.python.org/downloads/ and tick "Add python.exe to PATH",
    echo         or download the official TgWsProxy_windows.exe from
    echo         https://github.com/Flowseal/tg-ws-proxy/releases
    echo         and put it into the tg-ws-proxy folder. Then run this setup again.
    exit /b 1
)

if not exist "%VENV_PY%" (
    echo [TG WS] Creating a virtual environment...
    %PY_CMD% -m venv "%VENV_DIR%"
    if errorlevel 1 (
        echo [TG WS] Could not create the virtual environment.
        exit /b 1
    )
)

echo [TG WS] Installing dependencies. The first run can take a minute or two...
"%VENV_PY%" -m pip install --disable-pip-version-check -r "%TGWS_DIR%\requirements.txt"
if errorlevel 1 (
    echo [TG WS] Dependency installation failed. Check the internet connection and run the setup again.
    exit /b 1
)

"%VENV_PY%" -c "import customtkinter, pystray, PIL, httpx, h2, cryptography, certifi, psutil, pyperclip" >nul 2>&1
if errorlevel 1 (
    echo [TG WS] Dependency check failed. Delete the tg-ws-proxy\.venv folder and run the setup again.
    exit /b 1
)
echo ready>"%READY_FLAG%"
goto setup_launch


:setup_launch
call :launch
echo [TG WS] Waiting a few seconds for the proxy to start, then checking the Telegram WebSocket path...
ping -n 7 127.0.0.1 >nul
call :run_check
exit /b 0


:mode_check
if not exist "%CHECK_PS%" (
    echo [TG WS] The check script was not found: %CHECK_PS%
    exit /b 1
)
call :run_check
exit /b %errorlevel%


:run_check
powershell -NoProfile -ExecutionPolicy Bypass -File "%CHECK_PS%"
exit /b %errorlevel%


:launch
if exist "%OFFICIAL_EXE%" (
    start "" "%OFFICIAL_EXE%"
) else (
    start "" /d "%TGWS_DIR%" "%VENV_PYW%" "%TGWS_DIR%\windows.py"
)
echo [TG WS] Telegram WS proxy started. Use its tray icon: "Open in Telegram" connects Telegram Desktop.
exit /b 0


:is_ready
if exist "%OFFICIAL_EXE%" exit /b 0
if not exist "%READY_FLAG%" exit /b 1
if not exist "%VENV_PYW%" exit /b 1
exit /b 0


:is_running
if not exist "%RUNNING_PS%" exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "%RUNNING_PS%" "%TGWS_DIR%" >nul 2>&1
exit /b %errorlevel%


:find_python
set "PY_CMD="
py -3 -c "import sys; sys.exit(0 if sys.version_info[:2] >= (3, 8) else 1)" >nul 2>&1
if not errorlevel 1 (
    set "PY_CMD=py -3"
    exit /b 0
)
python -c "import sys; sys.exit(0 if sys.version_info[:2] >= (3, 8) else 1)" >nul 2>&1
if not errorlevel 1 (
    set "PY_CMD=python"
    exit /b 0
)
exit /b 1
