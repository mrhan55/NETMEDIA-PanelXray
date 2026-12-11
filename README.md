# NETMEDIA-PanelXray

Panel Xray + SSH tunneling (VLESS/VMess/Trojan x WS/gRPC/HTTPUpgrade) dengan SNI/WC/TLS, SSH over WebSocket, menu TUI, backup otomatis, dan bot Telegram. Dirancang agar berjalan di **VPS biasa maupun sandbox unprivileged** (1 port publik).

> Repo ini **private**. Jangan commit secret (CF token, bot token, password) — semua dimasukkan saat instalasi interaktif.

## Fitur

- **Xray core**: VLESS / VMess / Trojan, transport **WebSocket / gRPC / HTTPUpgrade**
- **SSN/WC/TLS**: wildcard TLS cert via ACME DNS-01 (Cloudflare), `rejectUnknownSni=false`
- **SSH over WebSocket**: Dropbear internal → nginx `:443` path `/ssh`, siap buat HTTP Custom / Dark Tunnel
- **Bug host inject**: diatur saat install & bisa diganti lewat menu atau bot
- **Menu TUI** (`menu.sh`): tambah/hapus user, list, config klien, status, backup
- **Backup otomatis** via cron (kirim ke Telegram)
- **Bot Telegram**: `/add /del /list /info /bughost /backup`
- **Auto-detect** systemd vs non-systemd (sandbox)

## Struktur

```
install.sh          # installer utama (interaktif)
menu.sh             # menu kelola user
lib/common.sh       # helper: env, user db, systemd detect, telegram
lib/license.sh      # validasi username/password installer
lib/gen-xray.sh     # generate config Xray dari env
lib/gen-nginx.sh    # generate config nginx (WS route + SSH WS)
scripts/add-ssh-user.sh
scripts/backup.sh   # backup + kirim Telegram
scripts/bot.sh      # bot Telegram long-poll
conf/               # (runtime) config.json, nginx site
```

## Instalasi

```bash
bash install.sh
```

Installer akan menanyakan (interaktif):
- Domain (mis. `namadomain.com`)
- Subdomain wildcard ya/tidak
- Mode TLS: 1=TLS, 2=non-TLS, 3=keduanya
- Cloudflare API token (untuk ACME DNS-01)
- Bot Telegram token + chat ID
- Bug host inject
- Port TLS / non-TLS / Dropbear internal
- Username + password admin pertama

Installer wajib divalidasi **username lisensi** (default: `katsuki`) — bisa diubah lewat menu.

### Setelah install

```bash
bash menu.sh                 # kelola user
bash scripts/bot.sh          # jalankan bot
```

Cron backup otomatis (jam 03:00) sudah terpasang.

## Catatan penting

- Sandbox unprivileged: **tidak** butuh iptables/UDP — semua via TCP 443 + userspace.
- Layanan tanpa systemd dijalankan via `.ctl` script + cron.
- SlowDNS / UDP custom: **tidak** didukung (butuh UDP inbound) — di luar scope.
