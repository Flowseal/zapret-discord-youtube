@echo off
chcp 65001 > nul
:: NEPEGNIK VERSION - single entry point.
:: Opens the service manager (it asks for administrator rights itself).
:: From there you can start any strategy, install the Windows service,
:: update the hosts IP substitution and launch the Telegram WS proxy.
::
:: zapret-discord-youtube : https://github.com/Flowseal/zapret-discord-youtube
:: tg-ws-proxy            : https://github.com/Flowseal/tg-ws-proxy

cd /d "%~dp0"
call "%~dp0service.bat"
