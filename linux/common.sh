# Общая часть для всех стратегий
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
Z="${ZAPRET2:-/opt/zapret2}"
NFQWS="${NFQWS:-$Z/nfq2/nfqws2}"
L="$ROOT/lists"
QNUM=200
MARK=0x40000000

[[ $EUID -eq 0 ]] || { echo "Запустите через sudo"; exit 1; }
[[ -x $NFQWS ]] || { echo "Нет nfqws2: $NFQWS (задайте NFQWS=... ZAPRET2=...)"; exit 1; }

[[ -f $L/ipset-exclude-user.txt ]] || echo "203.0.113.113/32" > "$L/ipset-exclude-user.txt"
[[ -f $L/list-general-user.txt ]] || echo "domain.example.abc" > "$L/list-general-user.txt"
[[ -f $L/list-exclude-user.txt ]] || echo "domain.example.abc" > "$L/list-exclude-user.txt"

stop_nft() { nft delete table inet zapret_flow 2>/dev/null || true; }

start_nft() {
  trap stop_nft EXIT
  stop_nft
  nft -f - <<NFT
table inet zapret_flow {
  chain post {
    type filter hook postrouting priority 101;
    meta mark & $MARK != 0 return
    tcp dport { $1 } ct original packets 1-20 queue num $QNUM bypass
    udp dport { $2 } ct original packets 1-20 queue num $QNUM bypass
  }
}
NFT
  sysctl -qw net.netfilter.nf_conntrack_tcp_be_liberal=1
  cd "$ROOT/bin"
}

run() { "$NFQWS" --qnum=$QNUM --fwmark=$MARK "$@"; }
