@echo off
chcp 65001 > nul
:: 65001 - UTF-8

cd /d "%~dp0"
call service.bat status_zapret
call service.bat check_updates
call service.bat load_game_filter
call service.bat load_youtube_ws
call service.bat load_user_lists
call service.bat nepegnik_banner
echo:

set "BIN=%~dp0bin\"
set "LISTS=%~dp0lists\"
set "LUA=%~dp0lua\"
cd /d %BIN%

start "zapret: %~n0" /min "%BIN%winws2.exe" --wf-tcp-out=80,443,2053,2083,2087,2096,8443,%GameFilterTCP% --wf-udp-out=443,19294-19344,50000-50100,%GameFilterUDP% %YoutubeWSOptions% ^

--blob=zero4:0x0F ^

--lua-init=@"%LUA%blobs.lua" ^
--lua-init=@"%LUA%zapret-lib.lua" ^
--lua-init=@"%LUA%zapret-antidpi.lua" ^
--lua-init=@"%LUA%quic-upgrade.lua" ^

--template=i ^
--ipset-exclude="%LISTS%ipset-exclude.txt" --ipset-exclude="%LISTS%ipset-exclude-user.txt" ^
--new ^

--template=h ^
--hostlist-exclude="%LISTS%list-exclude.txt" --hostlist-exclude="%LISTS%list-exclude-user.txt" ^
--import=i ^
--new ^

%YoutubeWSProfile% ^
--name="Domain Quic" ^
--filter-udp=443 ^
--hostlist="%LISTS%list-general.txt"         --hostlist="%LISTS%list-general-user.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_rutube:repeats=5 ^
--lua-desync=quic_upgrade ^
--new ^

--name="Discord Voice" ^
--filter-udp=19294-19344,50000-50100 ^
--filter-l7=discord,stun ^
--payload=discord_ip_discovery,stun ^
--lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 ^
--new ^

--name="Discord Media" ^
--filter-tcp=2053,2083,2087,2096,8443 ^
--hostlist-domains=discord.media ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--new ^

--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:ip_id=zero:repeats=7 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2:ip_id=zero ^
--new ^

--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt"         --hostlist="%LISTS%list-general-user.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--new ^

--name="IP Quic" ^
--filter-udp=443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=quic_initial ^
--lua-desync=fake:blob=quic_google:repeats=11 ^
--new ^

--name="IP TLS" ^
--filter-tcp=80,443,8443 ^
--ipset="%LISTS%ipset-all.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--new ^

--name="GameFilter TCP" ^
--filter-tcp=%GameFilterTCP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n4 ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_ts=-600000:repeats=8 ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2 ^
--payload=unknown ^
--lua-desync=fake:blob=zero4:tcp_ts=-600000:ip_id=zero:repeats=11 ^
--lua-desync=fake:blob=tls_sferum:tls_mod=rnd,sni=www.google.com:tcp_ts=-600000:repeats=8:payload=all ^
--lua-desync=multisplit:pos=1,midsld-1,endhost-1:seqovl=717:seqovl_pattern=tls_google2:payload=all ^
--new ^

--name="GameFilter UDP" ^
--filter-udp=%GameFilterUDP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n3 ^
--payload=all ^
--lua-desync=fake:blob=ACTIVE_GAME:repeats=10:payload=all

:: NEPEGNIK VERSION: hosts IP substitution and Telegram WS proxy, run once the bypass is up
ping -n 3 127.0.0.1 > nul
call service.bat nepegnik_hosts
call service.bat nepegnik_tgws
