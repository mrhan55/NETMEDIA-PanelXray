# NETMEDIA-PanelXray

Panel manajemen Xray (VLESS/VMess/Trojan) dengan WebSocket, gRPC, dan HTTP Upgrade.  
Dilengkapi SSH over WebSocket, menu TUI, bot Telegram, backup otomatis, dan instalasi sandbox-safe.

## Fitur

- Instalasi cepat: satu perintah `bash <(curl -sL https://raw.githubusercontent.com/mrhan55/NETMEDIA-PanelXray/refs/heads/main/install.sh)`
- Support sistem **systemd** dan **sandbox** (non‑systemd) tanpa `pkill` dan `jq`
- Lisensi: password installer default `*******`; bisa diubah setelah instalasi
- Dukungan Cloudflare TLS wildcard (DNS-01) via acme.sh
- Bot Telegram untuk manajemen user dan backup
- Backup otomatis harian + hapus otomatis > 7 hari
- Expiry user otomatis (sweep setiap 10 menit)
- Multi‑path: WS, gRPC, HTTP Upgrade
- Menu interaktif dengan TUI sederhana

## Instalasi

```bash
sudo -i
bash <(curl -sL https://raw.githubusercontent.com/mrhan55/NETMEDIA-PanelXray/refs/heads/main/install.sh)
```
Note: walau secara otomatis paket package requirements sudah include 
      , bisa di lakukan manual
```bash
apt-get install -y curl wget unzip openssl cron ca-certificates nginx dropbear qrencode bc
```
Selama instalasi, Anda akan diminta:
1. Password installer (default: `*******`)
2. Domain (misal: `publik.example.com`)
3. Mode TLS (1: TLS only, 2: non‑TLS only, 3: keduanya)
4. Cloudflare API Token (opsional, untuk wildcard cert)
5. Token Bot Telegram dan Chat ID (opsional)
6. Path‑path kustom (bisa default)
7. Port‑port

Setelah selesai, jalankan `netmedia` untuk membuka menu, atau periksa status dengan `svc status xray`.

## Cara Menggunakan

Setelah instalasi, login ke server dan ketik `netmedia` untuk menu utama.

### Menu Utama

```
NETMEDIA-PanelXray
1. Tambah user
2. Hapus user
3. Daftar user
4. Info user (link config)
5. Perpanjang user
6. Ganti password user
7. Ubah bug host (SNI)
8. Backup manual
9. Restart Xray / Nginx / Dropbear
10. Status layanan
11. Ganti password installer
12. Keluar
```

### Bot Telegram

Jika token bot diberikan, Anda dapat mengendalikan panel dari Telegram dengan perintah:

```
/add USER PASS DAY
/del USER
/list
/info USER
/renew USER DAY
/passwd USER PASS
/bughost HOST
/status
/backup
/restart
/traffic (coming soon)
```

### Backups

Backup harian (pukul 03:00) disimpan di `backups/` dan dikirim ke Telegram jika bot aktif.

## Lisensi

Password default dapat diubah melalui menu (opsi 11). Proyek ini open‑source di bawah lisensi MIT.

## Kontribusi

Pull request dan issue disambut.

## Catatan

- Pastikan domain sudah mengarah ke IP server.
- Untuk TLS otomatis, atur DNS record dengan Cloudflare dan berikan API Token.
- Di sandbox (container tanpa systemd), service dijalankan via PID file dan dipantau dengan cron/svc script.
