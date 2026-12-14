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

--blob=zero4:0x00000000 ^

--lua-init=@"%LUA%blobs.lua" ^
--lua-init=@"%LUA%zapret-lib.lua" ^
--lua-init=@"%LUA%zapret-antidpi.lua" ^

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
--lua-desync=fake:blob=quic_google2:repeats=3:ip_id=zero ^
--lua-desync=fake:blob=quic_google3:repeats=2:ip_id=zero ^
--lua-desync=send:repeats=1:dir=out:ip_id=zero ^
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
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--new ^

--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=zero4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:ip_id=zero:repeats=5 ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:ip_id=zero:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:ip_id=zero:repeats=6 ^
--new ^

--name="Domain TLS" ^
--filter-tcp=80,443 ^
--hostlist="%LISTS%list-general.txt"         --hostlist="%LISTS%list-general-user.txt" ^
--import=h ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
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
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--new ^

--name="GameFilter TCP" ^
--filter-tcp=%GameFilterTCP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n3 ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=fake_default_tls:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--payload=http_req ^
--lua-desync=fake:blob=tls_sferum:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8 ^
--payload=unknown ^
--lua-desync=fake:blob=tls_sferum:tls_mod=rnd,sni=www.google.com:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8:payload=all ^
--lua-desync=fakedsplit:pos=1,sld+2,midsld-1:nofake4:tcp_seq=2:tcp_ack=-66000:tcp_ts_up:repeats=8:payload=all ^
--new ^

--name="GameFilter UDP" ^
--filter-udp=%GameFilterUDP% ^
--ipset="%LISTS%ipset-all.txt" ^
--import=i ^
--out-range=-n2 ^
--payload=all ^
--lua-desync=fake:blob=ACTIVE_GAME:repeats=10:payload=all

:: NEPEGNIK VERSION: hosts IP substitution and Telegram WS proxy, run once the bypass is up
ping -n 3 127.0.0.1 > nul
call service.bat nepegnik_hosts
call service.bat nepegnik_tgws
