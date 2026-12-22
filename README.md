# NETMEDIA-PanelXray

Panel manajemen Xray (VLESS/VMess/Trojan) dengan WebSocket, gRPC, dan HTTP Upgrade.
Dilengkapi SSH over WebSocket, menu TUI, bot Telegram, backup otomatis, dan instalasi sandbox-safe.

---

## Daftar Isi

- [Instalasi](#instalasi)
  - [Instalasi cepat](#instalasi-cepat)
  - [Instalasi via clone](#Instalasi-via-clone)
  - [Yang ditanyakan saat instalasi](#yang-ditanyakan-saat-instalasi)
  - [Update (aman, data lama tidak berubah)](#update-aman-data-lama-tidak-berubah)
  - [Bootstrap otomatis](#bootstrap-otomatis)
- [Fitur](#fitur)
  - [Xray & protokol](#xray--protokol)
  - [SSH over WebSocket](#ssh-over-websocket)
  - [Cloudflare Tunnel](#cloudflare-tunnel)
  - [Keepalive / watchdog otomatis](#keepalive--watchdog-otomatis)
  - [Bot Telegram](#bot-telegram)
  - [Backup & expiry](#backup--expiry)
  - [SlowDNS / DNS tunnel](#slowdns--dns-tunnel)
- [Cara Menggunakan](#cara-menggunakan)
  - [Menu utama](#menu-utama)
  - [Generate link akun](#generate-link-akun)
  - [Bug: SNI vs WS vs WC](#bug-sni-vs-ws-vs-wc)
  - [Bot Telegram](#bot-telegram-1)
  - [Backups](#backups)
- [Lisensi](#lisensi)
- [Kontribusi](#kontribusi)
- [Catatan](#catatan)

---

## Instalasi

### Instalasi cepat

```bash
sudo -i
bash <(curl -sL https://raw.githubusercontent.com/mrhan55/NETMEDIA-PanelXray/refs/heads/main/install.sh)
```
### Instalasi via clone

```bash
git clone https://github.com/mrhan55/NETMEDIA-PanelXray && cd NETMEDIA-PanelXray
sudo bash install.sh
```

Opsi non-interaktif: `--yes` (tanpa konfirmasi), `--no-deps` (lewati apt).

Installer otomatis mendeteksi host: **VPS biasa (systemd)** atau **sandbox (container/LXC tanpa systemd)**, lalu memilih cara menjalankan layanan yang sesuai. Tidak butuh `jq` dan tidak memakai `pkill`.

Kebutuhan paket (sudah dipasang otomatis, bisa manual):

```bash
apt-get install -y curl wget unzip openssl cron ca-certificates nginx dropbear qrencode bc
```

### Yang ditanyakan saat instalasi

1. Password installer (diberikan oleh pemilik panel)
2. Domain (misal: `publik.example.com`)
3. Mode TLS (1: TLS only, 2: non-TLS only, 3: keduanya)
4. Cloudflare API Token (opsional, untuk wildcard cert DNS-01)
5. Token Bot Telegram dan Chat ID (opsional)
6. **Cloudflare Tunnel token** (opsional, dari Zero Trust → Tunnels → run token; kosongkan = skip)
7. Bug host inject (opsional)
8. Path-path kustom (bisa default)
9. Port-port (TLS, non-TLS, alternatif nginx, Dropbear internal; BHTTP/HCR opsional)
10. **SlowDNS / DNS tunnel (opsional)**: pasang? NS utama, NS HC, port UDP dnstt (5300), port UDP hc-server (5301), upstream, dnsdist :53
11. User admin pertama (username, password SSH, expiry)

Setelah selesai, jalankan `netmedia` untuk membuka menu, atau periksa status dengan `svc status xray`.

### Update (aman, data lama tidak berubah)

```bash
sudo -i
bash install.sh --update          # dari folder repo yang sudah di-clone
# atau
bash <(curl -sL https://raw.githubusercontent.com/mrhan55/NETMEDIA-PanelXray/refs/heads/main/install.sh) --update
```

Yang dijaga saat `--update`:
- Backup otomatis dibuat dulu (`backups/pre-update-<waktu>.tar.gz`).
- Setting tunnel, path, port, token bot, dan IP tersimpan dipakai apa adanya (tanpa prompt yang bisa mengubahnya).
- Akun user/admin **tidak** dibuat ulang atau dihapus.
- `apt` dilewati kalau dependensi sudah ada.
- Di akhir, hash `users.db`, `bugs.db`, dan `env` dibandingkan dengan sebelum update.

Ingin sekalian mengubah setting? Pakai `--update --reconfigure`.

Mode update hanya jalan kalau sudah ada instalasi lama; kalau belum, jalankan instalasi biasa.

### Bootstrap otomatis

Kalau `install.sh` dijalankan tanpa folder `lib/` di sampingnya (misalnya `curl | bash`), script akan mengunduh repo ke folder sementara lalu melanjutkan. Di instalasi repo lengkap blok ini dilewati total. Matikan paksa dengan `NETMEDIA_NO_BOOTSTRAP=1`.

---

## Fitur

### Xray & protokol

- VLESS, VMess, Trojan × WebSocket, HTTP Upgrade, gRPC.
- TLS mode fleksibel: TLS only, non-TLS only, atau keduanya.
- Path dan port bisa dikustom saat instalasi.
- Bug host / SNI registry dengan tipe `sni`, `ws`, `wc` (lihat [Bug: SNI vs WS vs WC](#bug-sni-vs-ws-vs-wc)).
- Generate link akun rapi per mode: label `#LABEL-user`, strip pemisah, dan suffix `nTLS` untuk non-TLS.

### SSH over WebSocket

- Dropbear internal di `127.0.0.1` (default port 143) yang di-proxy nginx lewat path WS (default `/ssh`).
- Blok SSH ikut tampil di detail akun, baik di terminal maupun bot Telegram:

```
----- [SSH] -----
 Host       : contoh.domain.com
 Port WS    : 443 (lewat WS path /ssh)
 Port nonTLS: 80 (langsung, tanpa WS)
 User       : netmedia
 Password   : ****
```

### Cloudflare Tunnel

- Setup tunnel bisa langsung dari installer (opsional): tempel token, cloudflared diunduh otomatis sesuai arsitektur.
- Token disimpan di `/etc/cloudflared.token` (mode 600) dan di `env` sebagai `CF_TOKEN_NGCF_TUNNEL`.
- VPS systemd: dibuat unit `cloudflared.service`.
- Sandbox: dijalankan lewat cron keepalive.
- Status tunnel tampil di menu Service (`Cloudflare Tunnel : running / stopped`).

### Keepalive / watchdog otomatis

Satu script `scripts/keepalive.sh` yang dipasang sebagai cron tiap menit + `@reboot`, dengan mode otomatis:

| Host | Cara kerja |
|---|---|
| VPS biasa (systemd) | cek unit `cron`, `nginx`, `cloudflared`, `netmedia-*`; start yang mati |
| Sandbox (tanpa systemd) | start layanan lewat `svc` dan `cron` init.d, plus `cloudflared` dari token |

Paksa mode tertentu: `NETMEDIA_KEEPALIVE_MODE=systemd|sandbox`.

### Bot Telegram

- Reply Keyboard, Command Menu, dan Inline Keyboard (detail di [Bot Telegram](#bot-telegram-1)).
- Manajemen user, generate akun, status layanan, trafik, backup, dan restart layanan dari chat.
- Kalau teks menu lebih dari 4000 karakter, dikirim sebagai file `.txt` (aman dari batas 4096 Telegram).

### SlowDNS / DNS tunnel

Modul opsional (`lib/slowdns.sh`) yang membuat akun panel bisa dipakai di aplikasi tunnel berbasis DNS (HTTP Custom, Tomato Tunnel, 1FTunnel, dnstt-client). Satu VPS melayani dua NS dengan satu keypair:

| Layanan | Binary | Port | NS | Klien |
|---|---|---|---|---|
| DNS tunnel (dnstt) | `dnstt-server` | UDP 5300 (`PORT_DNSTT`) | `ns.<domain>` | Tomato Tunnel (`dns_type TXT`), dnstt-client |
| DNS tunnel HC | `hc-server` | UDP 5301 (`PORT_SLOWDNS`) | `ns-hc.<domain>` | HTTP Custom (Method SlowDNS, Type FT) |
| Dispatcher | `dnsdist` | UDP/TCP 53 | kedua NS | opsional (`DNSDIST=y`) |

Keduanya murni forwarder TCP: upstream bisa diarahkan ke **SSH (22), VLESS, VMess, atau Trojan** (port inbound Xray). Ganti target kapan saja:

```bash
sed -i 's/^SLOWDNS_UP=.*/SLOWDNS_UP=127.0.0.1:10001/' /etc/netmedia-panel/env   # VLESS
sed -i 's/^SLOWDNS_UP2=.*/SLOWDNS_UP2=127.0.0.1:10002/' /etc/netmedia-panel/env  # VMess (NS HC)
systemctl restart netmedia-dnstt netmedia-dnstt-hc
```

Yang disiapkan installer otomatis:

1. Binary `dnstt-server` + `hc-server` dari release `risqinf/autoscript`, **diverifikasi checksum `.sha256`** sebelum dipakai.
2. Satu keypair di `/etc/slowdns/` (`slowdns-server.key/.pub`; `dnstt-server.key` symlink); public key disimpan di `env` (`SLOWDNS_DNS_PUB`, `SLOWDNS_HC_PUB`).
3. Unit systemd `netmedia-dnstt` + `netmedia-dnstt-hc` (sandbox: pidfile lewat keepalive).
4. `dnsdist` di :53 meneruskan ke kedua port (bisa dimatikan dengan `DNSDIST=n`).
5. Kartu koneksi (`slowdns_info`) untuk menu/bot: NS, port, pubkey, tipe record, upstream.

DNS publik yang wajib ada di Cloudflare (DNS-only, jangan proxied):

```
A   ns      -> IP VPS          NS  ns     -> ns.<domain>
A   ns-hc   -> IP VPS          NS  ns-hc  -> ns-hc.<domain>
```

Syarat host: UDP 53 + 5300 terbuka di security group VPS, `systemd-resolved` tidak memegang port 53 (`DNSStubListener=no`), dan `PasswordAuthentication yes` untuk akun tunnel berbasis password.

### Backup & expiry

- Backup harian pukul 03:00, disimpan di `backups/`, dikirim ke Telegram bila bot aktif, dan file lama > 7 hari dihapus.
- Expiry user otomatis: sweep tiap 10 menit.

---

## Cara Menggunakan

Setelah instalasi, login ke server dan ketik `netmedia` untuk menu utama.

### Menu utama

```
NETMEDIA-PanelXray
 1. Tambah user
 2. Hapus user
 3. List user (aktif + expired)
 4. Info akun user (link, QR, export)
 5. Status layanan & trafik per user
 6. Ganti password user
 7. Ubah expiry / perpanjang user
 8. Bug & SNI (daftar / tambah / tes / aktif)
 9. Kelola domain, port, sertifikat
10. Start / stop / restart layanan
11. Backup sekarang
12. Restore backup
13. Ubah password lisensi panel
14. Uninstall panel
 0. Keluar
```

### Generate link akun

Lewat CLI:

```bash
bash lib/gen-links.sh USER                    # semua link (TLS + non-TLS) + SSH
bash lib/gen-links.sh USER --detail --raw      # template lengkap: spek + link per mode + SSH
bash lib/gen-links.sh USER --spec-brief --raw  # spek ringkas
bash lib/gen-links.sh USER --json              # ringkasan JSON per mode
bash lib/gen-links.sh USER --bug ID            # pakai bug tertentu (kosong = polos)
```

Contoh `--detail --raw`:

```
=====-XRAY&SSH by NETMEDIA=======
Remarks : netmedia
Domain  : contoh.domain.com
Uuid/Id : xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
Quota   : unlimited
=================================
Port TLS   : 443   (alternatif: 8443, 8880)
Port nonTLS: 80   (alternatif: 2082, 2083, 3128)
=================================
...
#VLESS-WS-nTLS-netmedia
vless://xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx@contoh.domain.com:80?security=none&fp=chrome&type=ws&host=contoh.domain.com&path=%2Fvless
=================================
#VMESS-WS-nTLS-netmedia
vmess://...
=================================
```

Saat generate link di menu 4, panel menampilkan daftar bug dan meminta pilihan: nomor bug tertentu, `0` untuk config polos, atau Enter untuk mengikuti bug aktif. Pilihan itu hanya berlaku untuk config yang di-generate saat itu; akun tetap polos dan tidak menyimpan bug.
Opsi "Simpan link ke file?" menyimpan hasil `--detail` (termasuk SSH) ke `exports/`.

### Bug: SNI vs WS vs WC

Satu hal yang sering tertukar: **port dan TLS/non-TLS itu lapisan transport**, sedangkan **tipe bug itu lapisan penempatan host di config**. Ketiganya bisa dikombinasikan, tapi tidak semuanya valid.

| Aspek | Artinya |
|---|---|
| Port / TLS Mode | hanya pintu masuk: port 443 (TLS), port 80 (non-TLS), atau keduanya |
| Network | bentuk koneksi di dalam port itu: `ws`, `httpupgrade`, `grpc` |
| Tipe bug | di field mana host "jalan gratis" ditempel |

| Tipe | Ditempel di | Wajib TLS? | Network yang masuk akal |
|---|---|---|---|
| `sni` | `sni` / `serverName` | ya | semua (`ws`, `httpupgrade`, `grpc`) |
| `ws`  | header `Host` | tidak | `ws`, `httpupgrade` |
| `wc`  | `Host` + `sni` (wildcard lewat CDN) | ya | `ws`, `httpupgrade` |

Karena itu forum memisahkan bug jadi 3 tipe: yang berbeda bukan port-nya, tapi **mode config mana yang dioverride**. Bug WS tidak berguna di gRPC (gRPC tidak membawa header Host seperti HTTP/1.1), dan bug SNI tidak berguna bila koneksi non-TLS (tidak ada handshake TLS yang membawa SNI).

Tipe bug menentukan otomatis:
- field mana yang dioverride (`sni` saja, `Host` saja, atau keduanya),
- apakah link non-TLS masih dibuat (bug SNI/WC hanya TLS),
- network mana yang dilewati (bug WS/WC melewati gRPC).

Admin cukup menambah bug dan memilih tipenya; link klien mengikuti bug aktif tanpa menyunting manual. Untuk tes cepat: menu 8 lalu pilih 2, atau langsung `bash scripts/bug-test.sh HOST TIPE SNI PATH`.

### Bot Telegram

Bot punya tiga lapis navigasi (semua lewat tombol, tanpa harus mengetik `/`):

- **Reply Keyboard** tetap di bawah chat: `👤 User`, `🐛 Generate`, `📊 Status`, `💾 Backup`.
- **Command Menu** (`/` di Telegram) berisi perintah yang sama dengan menu teks.
- **Inline Keyboard** di setiap pesan menu, diedit di tempat (tidak menumpuk pesan).

Menu utama (`/start` atau `/menu`) menawarkan: User (list semua, tambah akun, info/generate, hapus), Generate akun (pilih bug dulu, `0` = config polos), Status layanan (detail service + trafik + tombol restart per layanan), Backup (file .tar.gz terenkripsi dikirim sebagai dokumen), dan Trafik per user.

Detail akun per user menampilkan Xray (semua mode) **plus SSH** dalam satu pesan. Generate per bug tetap ringkas: mode + link saja.

Perintah teks tetap bekerja:

```
/add USER PASS DAY
/del USER
/list
/info USER
/renew USER DAY
/passwd USER PASS
/bug / /bughost HOST
/status
/backup
/restart
/traffic
```

### Backups

Backup harian (pukul 03:00) disimpan di `backups/` dan dikirim ke Telegram jika bot aktif. File backup lebih dari 7 hari dihapus otomatis. Restore lewat menu 12.

---

## Lisensi

Password default dapat diubah melalui menu (opsi 13). Proyek ini open-source di bawah lisensi MIT.

## Kontribusi

Pull request dan issue disambut di [github.com/mrhan55/NETMEDIA-PanelXray](https://github.com/mrhan55/NETMEDIA-PanelXray).

## Catatan

- Pastikan domain sudah mengarah ke IP server.
- Untuk TLS otomatis, atur DNS record dengan Cloudflare dan berikan API Token.
- Di sandbox (container tanpa systemd), service dijalankan via PID file dan dipantau dengan cron/svc script.
- Di VPS biasa, service berjalan lewat systemd dan tetap dijaga watchdog yang sama.
