#!/usr/bin/env bash
# general (ALT5) для Linux (zapret2 / nfqws2). Запуск: sudo bash linux/general-alt5.sh
set -euo pipefail
source "$(dirname "$(realpath "$0")")/common.sh"
start_nft "80,443,2053,2083,2087,2096,8443" "443,19294-19344,50000-50100"
run \
  --lua-init=@"$ROOT/lua/blobs.lua" \
  --lua-init=@"$Z/lua/zapret-lib.lua" \
  --lua-init=@"$Z/lua/zapret-antidpi.lua" \
  --ipcache-hostname=1 \
  --ipcache-lifetime=86400 \
  --template=i \
  --ipset-exclude="$L/ipset-exclude.txt" --ipset-exclude="$L/ipset-exclude-user.txt" \
  --new \
  --template=h \
  --hostlist-exclude="$L/list-exclude.txt" --hostlist-exclude="$L/list-exclude-user.txt" \
  --import=i \
  --new \
  --name="Domain Quic" \
  --filter-udp=443 \
  --hostlist="$L/list-general.txt"         --hostlist="$L/list-general-user.txt" \
  --import=h \
  --payload=quic_initial \
  --lua-desync=fake:blob=quic_google2:repeats=5 \
  --lua-desync=fake:blob=quic_google3:repeats=1 \
  --lua-desync=udplen:increment=32:min=1200:max=1300 \
  --new \
  --name="Discord Voice" \
  --filter-udp=19294-19344,50000-50100 \
  --filter-l7=discord,stun \
  --payload=discord_ip_discovery,stun \
  --lua-desync=fake:blob=ACTIVE_DISCORD:repeats=6 \
  --lua-desync=fake:blob=quic_google3:repeats=1 \
  --new \
  --name="Domain TLS" \
  --filter-tcp=80,443,2053,2083,2087,2096,8443 \
  --hostlist="$L/list-general.txt" --hostlist="$L/list-general-user.txt" \
  --hostlist="$L/list-google.txt" \
  --import=h \
  --lua-desync=syndata \
  --payload=tls_client_hello,http_req \
  --lua-desync=fake:blob=tls_google3:tls_mod=rnd,dupsid,sni=www.google.com:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=7 \
  --lua-desync=fake:blob=stun2:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=3 \
  --lua-desync=multidisorder:pos=1,midsld:ip_id=zero \
  --new \
  --name="IP Quic" \
  --filter-udp=443 \
  --ipset="$L/ipset-all.txt" \
  --import=h \
  --payload=quic_initial \
  --lua-desync=fake:blob=quic_google:repeats=6
