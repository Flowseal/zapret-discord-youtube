# zapret-for-linux

Стратегии [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) для Arch Linux на движке [zapret2](https://github.com/bol-van/zapret2) от bol-van.

GameFilter и YouTube WS не перенесены.

## Установка

1. Зависимости:

```
sudo pacman -S --needed base-devel git nftables luajit libnetfilter_queue libnfnetlink libmnl libcap zlib
```

2. Движок zapret2:

```
git clone https://github.com/bol-van/zapret2 ~/zapret2
cd ~/zapret2
make systemd
sudo mkdir -p /opt/zapret2
sudo cp -a . /opt/zapret2/
```

3. Стратегии и сервис:

```
git clone -b linux https://github.com/FirkaBleyy/zapret-for-linux ~/zapret-for-linux
sudo mkdir -p /opt/zapret-flow
sudo cp -r ~/zapret-for-linux/. /opt/zapret-flow/
sudo chmod -R a+rX /opt/zapret-flow
sudo bash /opt/zapret-flow/linux/zapret.sh install
```

4. Запуск:

```
sudo zapretctl set general-alt12
sudo zapretctl enable
zapretctl status
```

## Команды

| Команда | Действие |
|---|---|
| `zapretctl` | меню |
| `zapretctl list` | список стратегий |
| `zapretctl set` | выбрать стратегию |
| `zapretctl start` / `stop` / `restart` | управление сервисом |
| `zapretctl enable` / `disable` | автозагрузка |
| `zapretctl status` / `logs` | состояние и журнал |
| `zapretctl uninstall` | удалить сервис |

## Обновление

```
cd ~/zapret-for-linux
git pull
sudo cp -r ~/zapret-for-linux/. /opt/zapret-flow/
sudo chmod -R a+rX /opt/zapret-flow
sudo zapretctl restart
```

## Благодарности

bol-van (zapret2) и Flowseal (стратегии и списки). Лицензия в `LICENSE.txt`.
