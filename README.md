# NETMEDIA-PanelXray

Panel manajemen Xray (VLESS/VMess/Trojan) dengan WebSocket, gRPC, dan HTTP Upgrade.  
Dilengkapi SSH over WebSocket, menu TUI, bot Telegram, backup otomatis, dan instalasi sandbox-safe.

## Fitur

- Instalasi cepat: satu perintah `bash <(curl -sL https://raw.githubusercontent.com/mrhan55/NETMEDIA-PanelXray/refs/heads/main/install.sh)`
- Support sistem **systemd** dan **sandbox** (non‑systemd) tanpa `pkill` dan `jq`
- Lisensi: installer meminta password lisensi; bisa diubah setelah instalasi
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
1. Password installer (diberikan oleh pemilik panel)
2. Domain (misal: `publik.example.com`)
3. Mode TLS (1: TLS only, 2: non‑TLS only, 3: keduanya)
4. Cloudflare API Token (opsional, untuk wildcard cert)
5. Token Bot Telegram dan Chat ID (opsional)
6. Path‑path kustom (bisa default)
7. Port‑port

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
Opsi lain: `--yes` (tanpa konfirmasi), `--no-deps` (lewati apt).
Mode update hanya jalan kalau sudah ada instalasi lama; kalau belum, jalankan instalasi biasa.

### Bootstrap otomatis (opsional)

Kalau `install.sh` dijalankan tanpa folder `lib/` di sampingnya (misalnya `curl | bash`), script akan mengunduh repo ke folder sementara lalu melanjutkan. Di instalasi repo lengkap blok ini dilewati total. Matikan paksa dengan `NETMEDIA_NO_BOOTSTRAP=1`.

## Cara Menggunakan

Setelah instalasi, login ke server dan ketik `netmedia` untuk menu utama.

### Menu Utama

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

Tipe bug sekarang menentukan otomatis:
- field mana yang dioverride (`sni` saja, `Host` saja, atau keduanya),
- apakah link non-TLS masih dibuat (bug SNI/WC hanya TLS),
- network mana yang dilewati (bug WS/WC melewati gRPC).

Admin cukup menambah bug dan memilih tipenya; link klien mengikuti bug aktif tanpa menyunting manual. Untuk tes cepat: menu 8 lalu pilih 2, atau langsung `bash scripts/bug-test.sh HOST TIPE SNI PATH`.

Saat generate link di menu 4, panel menampilkan daftar bug dan meminta pilihan: nomor bug tertentu, `0` untuk config polos, atau Enter untuk mengikuti bug aktif. Pilihan itu hanya berlaku untuk config yang di-generate saat itu; akun tetap polos dan tidak menyimpan bug. Lewat CLI: `bash lib/gen-links.sh USER --bug ID` (ID kosong = polos, ID tidak dikenal = error).

### Bot Telegram

Bot punya tiga lapis navigasi (semua lewat tombol, tanpa harus mengetik `/`):

- **Reply Keyboard** tetap di bawah chat: `👤 User`, `🐛 Generate`, `📊 Status`, `💾 Backup`.
- **Command Menu** (`/` di Telegram) berisi perintah yang sama dengan menu teks.
- **Inline Keyboard** di setiap pesan menu, diedit di tempat (tidak menumpuk pesan).

Menu utama (`/start` atau `/menu`) menawarkan: User (list semua, tambah akun, info/generate, hapus), Generate akun (pilih bug dulu, `0` = config polos), Status layanan (detail service + trafik + tombol restart per layanan), Backup (file .tar.gz terenkripsi dikirim sebagai dokumen), dan Trafik per user.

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

Backup harian (pukul 03:00) disimpan di `backups/` dan dikirim ke Telegram jika bot aktif.

## Lisensi

Password default dapat diubah melalui menu (opsi 11). Proyek ini open‑source di bawah lisensi MIT.

## Kontribusi

Pull request dan issue disambut.

## Catatan

- Pastikan domain sudah mengarah ke IP server.
- Untuk TLS otomatis, atur DNS record dengan Cloudflare dan berikan API Token.
- Di sandbox (container tanpa systemd), service dijalankan via PID file dan dipantau dengan cron/svc script.
