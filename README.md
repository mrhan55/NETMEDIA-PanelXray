# NETMEDIA-PanelXray

Panel Xray + SSH-over-WebSocket (VLESS/VMess/Trojan x WS/gRPC/HTTPUpgrade) dengan SNI/WC/TLS, SSH over WS, menu TUI, backup otomatis, dan bot Telegram. Berjalan di **VPS biasa (systemd)** maupun **sandbox unprivileged** (1 port publik).

> Repo ini **private**. Jangan commit secret (CF token, bot token, password) — semua dimasukkan saat instalasi interaktif.

## Fitur

- **Xray core**: VLESS / VMess / Trojan, transport **WebSocket / gRPC / HTTPUpgrade**
- **TLS wildcard** via ACME DNS-01 (Cloudflare) atau self-signed
- **SSH over WebSocket**: Dropbear internal -> nginx `:443` path `/ssh`, siap buat HTTP Custom / Dark Tunnel
- **Bug host inject**: diatur saat install & bisa diganti lewat menu atau bot
- **Menu TUI** (`netmedia` / `menu.sh`): tambah/hapus/list user, config klien, status, backup
- **Backup otomatis** via cron (kirim ke Telegram)
- **Expiry sweep** tiap 10 menit: user kadaluarsa dihapus otomatis
- **Bot Telegram**: `/add /del /list /info /renew /passwd /bughost /backup /status /restart`
- **Auto-detect** systemd vs non-systemd (sandbox)

## Arsitektur singkat

```
Client (HTTP Custom / v2rayNG)
  -> nginx :443 / :80  (SNI/WC routing, TLS)
    -> Xray (127.0.0.1:10000)  VLESS/VMess/Trojan
    -> Dropbear (127.0.0.1:143)  SSH-over-WS
```

Semua config disimpan di `/etc/netmedia-panel/env` dan `/etc/netmedia-panel/users.db`.

## Instalasi

### Persyaratan
- Server Debian/Ubuntu dengan akses `root`
- Domain yang sudah diatur DNS A record ke IP server (untuk TLS)
- (Opsional) Cloudflare API Token dengan permission DNS Edit untuk ACME wildcard
- (Opsional) Bot Telegram token + Chat ID admin

### Langkah 1 — clone / download
```bash
git clone https://github.com/MrHan55/NETMEDIA-PanelXray.git
cd NETMEDIA-PanelXray
chmod +x install.sh menu.sh lib/*.sh scripts/*.sh
```

Atau download versi rilis sebagai zip dari GitHub (tombol *Code -> Download ZIP*), lalu:
```bash
unzip NETMEDIA-PanelXray-main.zip
cd NETMEDIA-PanelXray-main
```

### Langkah 2 — jalankan installer
```bash
bash install.sh
```

Installer akan berhenti jika **password installer salah** (maksimal 3x coba, lalu instalasi dibatalkan). Password yang benar selalu ditanyakan pertama sebelum langkah lain.

> Password installer bisa diganti nanti dari menu (opsi 11).

### Langkah 3 — isi konfigurasi
Installer menanyakan berurutan:
1. **Domain** — misal `contoh.net` (DNS A/AAAA harus mengarah ke IP server ini)
2. **Mode TLS** — `1`=TLS/WC saja, `2`=non-TLS saja, `3`=keduanya (default)
3. **Cloudflare API Token** — kosongkan jika tidak pakai ACME (cert jadi self-signed, client perlu `allowInsecure=1`)
4. **Bot Telegram token + Chat ID** — kosongkan untuk skip bot
5. **Bug host inject** — kosongkan jika tidak pakai bug
6. **Path WS** untuk SSH/VLESS/VMess/Trojan (Enter untuk default)
7. **Port TLS / non-TLS / Dropbear internal** (Enter untuk default)
8. **User admin pertama** — username, password SSH, masa aktif (hari)

Installer lalu:
- mengunduh Xray core (arsitektur terdeteksi otomatis: x86_64 / arm64)
- generate `config.json` + config nginx, validasi dengan `xray run -test` / `nginx -t`
- issue cert wildcard via acme.sh (jika token CF terisi)
- buat unit systemd (Xray, Dropbear, Bot) **atau** fallback layanan non-systemd di sandbox
- pasang cron backup 03:00 + expiry sweep tiap 10 menit

### Langkah 4 — selesai
Installer mencetak link config admin (VLESS/VMess/Trojan). Simpan password admin di tempat aman.

## Pemakaian

```bash
netmedia            # buka menu TUI
bash menu.sh        # alternatif langsung dari folder
svc status xray     # cek status service (systemd & sandbox)
```

## Konfigurasi klien

Setelah user dibuat, link bisa diambil dari menu (**Info user**) atau bot Telegram (`/info USER`). Format tersedia:
- VLESS WS+TLS (Cloudflare CDN friendly)
- VMess WS+TLS
- Trojan WS+TLS
- gRPC & HTTPUpgrade juga tersedia di config yang sama
- SSH over WS untuk HTTP Custom: host = domain, port = 443, path = `/ssh`

## Bot Telegram

Hanya Chat ID admin yang dilayani. Perintah:
```
/add USER PASS DAY     tambah user
/del USER              hapus user
/list                  daftar user aktif
/info USER             tampilkan link config
/renew USER DAY        perpanjang masa aktif
/passwd USER PASS      ganti password SSH user
/bughost HOST          ganti bug host inject
/backup                backup sekarang (file dikirim ke chat)
/status /restart       status & restart Xray
```

## Backup & restore

- Otomatis jam 03:00 via cron: `/etc/netmedia-panel` di-*tarball* dan dikirim ke Telegram (retensi 7 hari).
- Manual: menu **Backup sekarang** atau `/backup` dari bot.

## Catatan penting

- Sandbox unprivileged: **tidak** butuh iptables/UDP — semua via TCP 443 + userspace.
- Prioritas aman: `set -x` debug tidak dikirim ke repo; tidak ada `pkill` yang membunuh proses lain.
- SlowDNS / UDP custom: **tidak** didukung (butuh UDP inbound) — di luar scope.

## Struktur repo

```
install.sh              installer utama (interaktif)
menu.sh                 menu TUI
lib/common.sh           helper: env, user DB, service control, telegram
lib/license.sh          validasi password installer
lib/gen-xray.sh         generate config Xray
lib/gen-nginx.sh        generate config nginx (WS routing + SSH WS)
lib/gen-links.sh        generate link config klien
scripts/add-ssh-user.sh buat/ubah user SSH sistem
scripts/backup.sh       backup + kirim Telegram
scripts/bot.sh          bot Telegram (long-poll)
scripts/expiry-sweep.sh hapus user kadaluarsa (cron)
```

## Lisensi

Penggunaan pribadi. Kode dibuat untuk administrasi server pribadi.
