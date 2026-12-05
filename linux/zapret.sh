#!/usr/bin/env bash
# CLI и systemd-сервис для стратегий из этой папки
set -euo pipefail
SELF="$(realpath "$0")"
DIR="$(dirname "$SELF")"
NAME=zapret-flow
UNIT="${UNIT_DIR:-/etc/systemd/system}/$NAME.service"
CONF="${CONF:-/etc/$NAME.conf}"

need_root() { [[ $EUID -eq 0 ]] || exec sudo bash "$SELF" "$@"; }
strategies() { (cd "$DIR" && ls general*.sh | sed 's/\.sh$//' | sort -V); }
current() { [[ -f $CONF ]] && cat "$CONF" || echo general; }

set_strategy() {
  local s="${1:-}"
  if [[ -z $s ]]; then
    PS3="Номер стратегии: "
    select s in $(strategies); do [[ -n $s ]] && break; done
    [[ -n $s ]] || return 1
  fi
  [[ $s == general* && -f $DIR/$s.sh ]] || { echo "Нет стратегии: $s"; return 1; }
  echo "$s" > "$CONF"
  echo "Выбрана: $s"
  if systemctl is-active -q $NAME; then systemctl restart $NAME; echo "Сервис перезапущен"; fi
}

install_service() {
  cat > "$UNIT" <<UNITEOF
[Unit]
Description=zapret2 (стратегии Flowseal)
After=network-online.target nftables.service
Wants=network-online.target

[Service]
ExecStart=/usr/bin/env bash "$SELF" run
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITEOF
  [[ -f $CONF ]] || echo general > "$CONF"
  systemctl daemon-reload
  ln -sf "$SELF" "${BIN_DIR:-/usr/local/bin}/zapretctl"
  echo "Установлено. Команда: zapretctl"
}

uninstall_service() {
  systemctl disable --now $NAME 2>/dev/null || true
  rm -f "$UNIT" "$CONF" "${BIN_DIR:-/usr/local/bin}/zapretctl"
  systemctl daemon-reload
  echo "Удалено"
}

usage() {
  cat <<HELP
zapretctl <команда>
  install        установить сервис
  uninstall      удалить сервис
  list           список стратегий
  set [имя]      выбрать стратегию
  start | stop | restart
  enable         включить автозапуск и запустить
  disable        выключить автозапуск и остановить
  status         состояние
  logs           журнал
  menu           меню
HELP
}

menu() {
  while true; do
    echo; echo "Стратегия: $(current) | Сервис: $(systemctl is-active $NAME || true)"
    echo "1) выбрать стратегию  2) запустить  3) остановить"
    echo "4) автозапуск вкл     5) автозапуск выкл"
    echo "6) статус             7) журнал     0) выход"
    read -rp "> " c || break
    case $c in
      1) set_strategy || true ;;
      2) systemctl restart $NAME || true ;;
      3) systemctl stop $NAME || true ;;
      4) systemctl enable --now $NAME || true ;;
      5) systemctl disable --now $NAME || true ;;
      6) systemctl status $NAME --no-pager || true ;;
      7) journalctl -u $NAME -n 40 --no-pager || true ;;
      0) break ;;
    esac
  done
}

cmd="${1:-menu}"
case $cmd in
  list) strategies ;;
  help|-h|--help) usage ;;
  run) exec bash "$DIR/$(current).sh" ;;
  *)
    need_root "$@"
    case $cmd in
      install) install_service ;;
      uninstall) uninstall_service ;;
      set) set_strategy "${2:-}" ;;
      start|stop|restart) systemctl "$cmd" $NAME ;;
      enable|disable) systemctl "$cmd" --now $NAME ;;
      status) systemctl status $NAME --no-pager ;;
      logs) journalctl -u $NAME -n 100 --no-pager ;;
      menu) [[ -f $UNIT ]] || install_service; menu ;;
      *) usage; exit 1 ;;
    esac ;;
esac
