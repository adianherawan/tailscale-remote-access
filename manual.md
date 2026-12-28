# Tailscale Remote Access — Manual

**Versi yang didokumentasikan:** `v2.0.0-dev.3`  
**Module ID:** `tailscale_adb`  
**Arsitektur binary:** Android ARM64 (`arm64-v8a`)

Tailscale Remote Access menggabungkan Wireless ADB yang dibatasi ke jaringan Tailscale dengan SSH root sementara untuk kondisi **Before First Unlock (BFU)**. Setelah Android pertama kali dibuka dan credential-encrypted (CE) storage tersedia, Dropbear dihentikan agar layanan OpenSSH milik Termux dapat menggunakan kembali port SSH.

> `v2.0.0-dev.3` adalah build pengembangan yang didokumentasikan di sini. Nama menu, perilaku, atau lokasi file dapat berubah pada versi berikutnya.

## 1. Cara kerja

| Layanan | Default | Perilaku |
|---|---:|---|
| Wireless ADB | TCP `5555` | Tetap aktif setelah boot dan setelah unlock selama ADB Guard diaktifkan. Akses jaringan dibatasi firewall ke interface/alamat Tailscale; loopback dapat diizinkan secara terpisah. |
| SSH BFU (Dropbear) | TCP `8022` | Hanya berjalan sebelum unlock pertama, menggunakan autentikasi public-key, dan hanya bind ke alamat Tailscale yang terdeteksi. Berhenti saat CE storage tersedia. |
| Termux OpenSSH | TCP `8022` | Layanan terpisah. Termux:Boot dapat menjalankannya setelah Android unlock sehingga port `8022` tersedia kembali untuk akun Termux. |

TailDroid tetap menjadi pengelola daemon Tailscale. Modul ini tidak memasang atau menjalankan daemon Tailscale sendiri.

## 2. Persyaratan

- Perangkat Android dengan ABI `arm64-v8a` untuk binary Dropbear yang disertakan.
- Root manager yang kompatibel dengan format modul KernelSU, misalnya MidoriSU/KernelSU yang digunakan dalam pengujian.
- Tailscale sudah terpasang, terautentikasi ke tailnet, dan memiliki interface Tailscale aktif ketika layanan akan digunakan.
- Akses root dan sebaiknya ADB USB untuk instalasi awal, pemulihan, serta pemeriksaan ketika jaringan belum tersedia.
- Pasangan SSH key milik administrator. Manual ini menggunakan key client Ed25519.
- Untuk perpindahan layanan setelah unlock: Termux, paket OpenSSH di Termux, aplikasi Termux:Boot, dan skrip startup Termux:Boot.

Pastikan port ADB dan SSH berbeda. Default `5555` dan `8022` tidak bentrok.

## 3. Instalasi modul

1. Unduh ZIP modul dari artefak/release proyek yang ingin dipasang.
2. Instal ZIP melalui aplikasi root manager, atau salin ZIP ke perangkat dan gunakan CLI manager. Contoh MidoriSU:

   ```sh
   adb push tailscale-remote-access-v2.0.0-dev.3.zip /data/local/tmp/tsra.zip
   adb shell su -c '/data/adb/ksud module install /data/local/tmp/tsra.zip'
   ```

3. Periksa pesan `Module installed successfully!`.
4. Reboot untuk menerapkan modul yang dipasang melalui direktori staging/update.
5. Setelah boot, periksa daftar modul dan pastikan `Tailscale Remote Access` aktif. WebUI akan terdeteksi jika direktori modul aktif berisi `webroot/index.html`.

Jangan gunakan opsi hot-install untuk build ini. Layanan BFU dan ADB diterapkan melalui tahap boot modul.

## 4. Penyimpanan dan konfigurasi

Semua konfigurasi persisten, key otorisasi, dan host key disimpan di `/data/adb/tailscale_adb/`. Data ini berada di lokasi yang tetap tersedia saat BFU.

| File/lokasi | Fungsi |
|---|---|
| `/data/adb/tailscale_adb/config.conf` | Konfigurasi ADB Guard. |
| `/data/adb/tailscale_adb/ssh/config.conf` | Konfigurasi SSH BFU. |
| `/data/adb/tailscale_adb/ssh/authorized_keys` | Public key client yang diizinkan masuk sebagai root melalui Dropbear. |
| `/data/adb/tailscale_adb/ssh/host_ed25519` | Private host key Dropbear yang dibuat otomatis dan dipertahankan antarboot. Rahasiakan file ini. |
| `/data/adb/tailscale_adb/ssh/host_ed25519.pub` | Public host key Dropbear untuk verifikasi fingerprint. |
| `/data/adb/tailscale_adb/ssh/dropbear.log` | Log proses Dropbear. |
| `/data/adb/tailscale_adb/ssh/supervisor.log` | Log supervisor SSH BFU. |
| `/data/adb/tailscale_adb/boot.log` | Output penerapan ADB saat boot. |

Konfigurasi default:

`config.conf`:

```ini
ENABLED=1
PORT=5555
ALLOW_LOOPBACK=1
```

`ssh/config.conf`:

```ini
ENABLED=1
PORT=8022
BFU_ONLY=1
```

Direktori data dan SSH seharusnya dimiliki root dan memiliki permission `700`. File konfigurasi, `authorized_keys`, serta private host key seharusnya memiliki permission `600`. Public host key dapat dibaca (`644`).

## 5. Menyiapkan SSH client key untuk BFU

Buat key Ed25519 di PC jika belum memilikinya:

```sh
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -C "android-bfu"
```

Private key `~/.ssh/id_ed25519` harus tetap berada di PC. **Jangan pernah menyalin private key ke HP.** Hanya file public key `~/.ssh/id_ed25519.pub` yang dipasang pada perangkat.

Contoh pemasangan melalui ADB USB (ubah serial perangkat sesuai hasil `adb devices`). Skrip ini memeriksa tipe key dan menghindari penambahan baris duplikat:

```sh
DEVICE="SERIAL_USB_PERANGKAT"
adb -s "$DEVICE" push ~/.ssh/id_ed25519.pub /data/local/tmp/tsra-client.pub

cat > /tmp/tsra-install-key.sh <<'ROOT_SCRIPT'
#!/system/bin/sh
DIR=/data/adb/tailscale_adb/ssh
PUB=/data/local/tmp/tsra-client.pub
AUTH="$DIR/authorized_keys"

[ -s "$PUB" ] || { echo "Public key tidak ditemukan"; exit 1; }
KEY=$(cat "$PUB")
case "$KEY" in
  ssh-ed25519\ *) ;;
  *) echo "Key harus berformat ssh-ed25519"; exit 1 ;;
esac

mkdir -p "$DIR"
touch "$AUTH"
if grep -qF "$KEY" "$AUTH"; then
  echo "Key sudah terpasang"
else
  printf '%s\n' "$KEY" >> "$AUTH"
  echo "Key ditambahkan"
fi
chown root:root /data/adb/tailscale_adb "$DIR" "$AUTH"
chmod 700 /data/adb/tailscale_adb "$DIR"
chmod 600 "$AUTH"
ROOT_SCRIPT

adb -s "$DEVICE" push /tmp/tsra-install-key.sh /data/local/tmp/tsra-install-key.sh
adb -s "$DEVICE" shell "su -c 'sh /data/local/tmp/tsra-install-key.sh'"
adb -s "$DEVICE" shell rm -f /data/local/tmp/tsra-client.pub /data/local/tmp/tsra-install-key.sh
rm -f /tmp/tsra-install-key.sh
```

Periksa bahwa file berisi setidaknya satu baris `ssh-ed25519` dan permission-nya benar:

```sh
adb -s "$DEVICE" shell su -c 'grep -c "^ssh-ed25519 " /data/adb/tailscale_adb/ssh/authorized_keys; ls -l /data/adb/tailscale_adb/ssh/authorized_keys'
```

Dropbear tidak akan membuka listener BFU jika belum menemukan key Ed25519 yang valid. Setelah key tersedia dan alamat Tailscale terdeteksi, modul membuat host key Ed25519 persisten secara otomatis.

## 6. Mengakses Wireless ADB

Pastikan perangkat terhubung ke tailnet dan ADB Guard berstatus aktif. Default alamat pada perangkat akan berbeda-beda; ambil IP Tailscale perangkat dari status TailDroid/Tailscale atau WebUI.

```sh
adb connect 100.x.y.z:5555
adb devices -l
adb -s 100.x.y.z:5555 shell
```

Ganti `100.x.y.z` dengan IPv4 Tailscale perangkat yang sebenarnya. Untuk memperoleh root dari shell ADB:

```sh
adb -s 100.x.y.z:5555 shell su -c id
```

ADB Guard mengatur listener ADB TCP, menerapkan firewall IPv4/IPv6, membatasi akses ke jaringan Tailscale, dan menjaga port tambahan/ephemeral milik `adbd`. Modul menggunakan properti `service.adb.listen_addrs` dengan listener `tcp:0,tcp:<PORT>` untuk menekan jalur mDNS ADB. Konfigurasi `ALLOW_LOOPBACK=1` hanya mengizinkan loopback melalui interface `lo`; opsi ini tidak membuka akses dari interface jaringan lain.

## 7. Mengakses SSH saat Before First Unlock

Ketika perangkat baru selesai boot dan masih terkunci:

- `sys.boot_completed` harus bernilai `1`.
- `sys.user.0.ce_available` belum bernilai `true`.
- Tailscale harus sudah aktif dan memiliki alamat IP.
- SSH harus diaktifkan dan `authorized_keys` harus berisi key Ed25519 yang valid.

Koneksi dari PC:

```sh
ssh -p 8022 -i ~/.ssh/id_ed25519 -o IdentitiesOnly=yes root@100.x.y.z
```

Ganti alamat contoh dengan IPv4 Tailscale perangkat. Akun SSH Dropbear adalah `root`. Server BFU hanya menerima autentikasi public-key; autentikasi password dinonaktifkan. TCP forwarding juga dinonaktifkan. Listener Dropbear hanya bind ke alamat IPv4/IPv6 Tailscale yang terdeteksi, dan firewall SSH menggunakan chain terpisah dari ADB.

### Verifikasi fingerprint host key

Pada koneksi pertama, SSH akan menampilkan fingerprint host key. Verifikasi fingerprint melalui jalur tepercaya sebelum menyimpannya ke `~/.ssh/known_hosts`. Untuk mengambil public host key dari perangkat melalui ADB:

```sh
adb -s "$DEVICE" shell "su -c 'cp /data/adb/tailscale_adb/ssh/host_ed25519.pub /data/local/tmp/tsra-host.pub && chmod 644 /data/local/tmp/tsra-host.pub'"
adb -s "$DEVICE" pull /data/local/tmp/tsra-host.pub ./tsra-host.pub
adb -s "$DEVICE" shell rm -f /data/local/tmp/tsra-host.pub
ssh-keygen -lf ./tsra-host.pub
```

Cocokkan fingerprint hasil tersebut dengan fingerprint yang ditampilkan klien SSH. Jangan mengabaikan peringatan host identification changed tanpa memverifikasi fingerprint terlebih dahulu.

## 8. Perilaku setelah unlock: handoff ke Termux OpenSSH

Ketika `sys.user.0.ce_available` berubah menjadi `true`, supervisor BFU akan:

1. Menghentikan proses Dropbear BFU.
2. Melepas rule dan chain firewall SSH BFU.
3. Mengakhiri supervisor BFU.
4. Membebaskan port SSH agar daemon Termux/OpenSSH dapat menggunakannya.

Wireless ADB tidak ikut dihentikan; ADB Guard tetap berjalan sesuai konfigurasi.

Agar Termux mengambil alih port `8022`, instal OpenSSH dan Termux:Boot. Buka Termux dan Termux:Boot setidaknya sekali, lalu buat skrip berikut di Termux pada `~/.termux/boot/10-start-sshd`:

```sh
#!/data/data/com.termux/files/usr/bin/sh

LOG="$HOME/.termux/boot/sshd.log"

if ! pgrep -x sshd >/dev/null 2>&1; then
    /data/data/com.termux/files/usr/bin/sshd -p 8022 >> "$LOG" 2>&1
fi
```

Atur permission dari Termux:

```sh
mkdir -p ~/.termux/boot
chmod 700 ~/.termux/boot
chmod 700 ~/.termux/boot/10-start-sshd
```

Konfigurasikan autentikasi OpenSSH Termux secara terpisah. Public key untuk login Termux biasanya diletakkan di `~/.ssh/authorized_keys` milik pengguna Termux, bukan di file `authorized_keys` modul BFU. Jangan menganggap kedua server berbagi host key atau akun: Dropbear menggunakan akun `root`, sedangkan Termux OpenSSH menggunakan pengguna Termux.

Setelah unlock, mungkin ada jeda singkat ketika port `8022` kosong sebelum Termux:Boot menjalankan `sshd`. Periksa proses dan listener sebelum mencoba koneksi. Bila Termux OpenSSH tidak dimulai otomatis, periksa aplikasi Termux:Boot, skrip startup, permission skrip, dan log `~/.termux/boot/sshd.log`.

Dropbear dan Termux OpenSSH memiliki host key yang berbeda. Karena itu, peringatan `REMOTE HOST IDENTIFICATION HAS CHANGED` saat berpindah server dapat terjadi. Verifikasi fingerprint host key Termux melalui jalur tepercaya, kemudian perbarui entri `[alamat]:8022` di `known_hosts` hanya setelah fingerprint cocok.

## 9. WebUI

Setelah modul aktif, buka aplikasi MidoriSU/Manager:

1. Masuk ke daftar **Modules**.
2. Pilih **Tailscale Remote Access**.
3. Buka WebUI modul.

WebUI menampilkan status ADB, firewall ADB, SSH BFU, firewall SSH, alamat IPv4/IPv6 Tailscale, serta counter paket ADB diterima/diblokir. WebUI menyediakan kontrol untuk:

- Mengaktifkan/menonaktifkan Wireless ADB, mengubah port, dan mengatur loopback.
- Me-restart `adbd`.
- Mengaktifkan/menonaktifkan SSH BFU, mengubah port, menghentikan, atau me-restart SSH.
- Menyalin perintah koneksi ADB dan SSH.

WebUI menggunakan API eksekusi root milik KernelSU-compatible Manager. Buka halaman dari dalam Manager, bukan sebagai halaman HTML biasa di browser. WebUI tidak menggantikan proses pemasangan public key; `authorized_keys` tetap harus dikelola melalui root shell/file.

## 10. Perintah kontrol dan status

Jalur controller utama:

```sh
/data/adb/modules/tailscale_adb/control.sh
```

Contoh pemanggilan dari ADB:

```sh
adb shell su -c '/data/adb/modules/tailscale_adb/control.sh status'
```

Perintah yang tersedia:

| Perintah | Fungsi |
|---|---|
| `status` | Status ADB, firewall, alamat Tailscale, counter paket, dan status SSH. |
| `summary` | Ringkasan ADB dan SSH. |
| `apply` | Terapkan ulang konfigurasi ADB dan firewall. |
| `restart-adbd` | Restart `adbd` menggunakan konfigurasi ADB yang aktif. |
| `save ENABLED PORT ALLOW_LOOPBACK` | Simpan konfigurasi ADB dan langsung terapkan. `ENABLED` dan `ALLOW_LOOPBACK` bernilai `0` atau `1`. |
| `disable-adb` | Hentikan ADB TCP dan lepas firewall saat ini. Untuk menyimpan keadaan disabled pada boot berikutnya, gunakan `save 0 PORT ALLOW_LOOPBACK`. |
| `ssh-status` | Status SSH BFU. |
| `ssh-start` | Aktifkan SSH; supervisor akan memulai listener jika syarat BFU, Tailscale, dan key terpenuhi. |
| `ssh-stop` | Nonaktifkan SSH dan hentikan listener BFU. |
| `ssh-restart` | Minta supervisor me-restart proses Dropbear. |
| `ssh-save PORT` | Simpan port SSH dan aktifkan SSH. Port harus berbeda dari port ADB. |

Contoh menyimpan ADB default dan SSH port `8022`:

```sh
adb shell su -c '/data/adb/modules/tailscale_adb/control.sh save 1 5555 1'
adb shell su -c '/data/adb/modules/tailscale_adb/control.sh ssh-save 8022'
```

Perintah `ssh-start`, `ssh-stop`, `ssh-restart`, dan `ssh-save` mengatur supervisor BFU; kondisi CE sudah unlocked tetap menyebabkan supervisor BFU melepas layanan.

## 11. Log dan troubleshooting

| Gejala | Pemeriksaan |
|---|---|
| ADB Tailscale tidak dapat tersambung | Periksa status TailDroid/Tailscale, alamat IP Tailscale, `control.sh status`, listener port ADB, serta firewall. Pastikan port yang digunakan sama dengan `PORT` di `config.conf`. |
| SSH BFU tidak listening | Pastikan perangkat masih BFU (`sys.user.0.ce_available` belum `true`), Tailnet aktif, `ENABLED=1`, port SSH tidak sama dengan port ADB, dan `authorized_keys` berisi baris `ssh-ed25519` yang valid. Periksa `ssh-status` dan log Dropbear/supervisor. |
| SSH berhenti setelah unlock | Ini perilaku yang diharapkan saat `BFU_ONLY=1`. Termux:Boot harus menjalankan Termux `sshd` untuk mengambil alih port `8022`. |
| Port `8022` kosong setelah unlock | Periksa apakah Termux:Boot terpasang/diaktifkan, skrip `~/.termux/boot/10-start-sshd` dapat dieksekusi, dan `sshd.log`. |
| WebUI belum terlihat | Pastikan modul aktif setelah reboot dan `/data/adb/modules/tailscale_adb/webroot/index.html` tersedia. Periksa dukungan WebUI di aplikasi Manager. |
| Host key berubah | BFU Dropbear dan Termux OpenSSH menggunakan host key berbeda. Verifikasi fingerprint server yang sedang aktif sebelum mengubah `known_hosts`. |

Perintah pemeriksaan yang berguna:

```sh
su -c '/data/adb/modules/tailscale_adb/control.sh status'
su -c 'cat /data/adb/tailscale_adb/boot.log'
su -c 'cat /data/adb/tailscale_adb/ssh/supervisor.log'
su -c 'cat /data/adb/tailscale_adb/ssh/dropbear.log'
su -c 'ss -lntp | grep -E ":(5555|8022)"'
su -c 'ip -brief address show tailscale0'
```

Jalankan perintah dengan konteks root (`su -c`) pada perangkat. Nama interface Tailscale dapat berupa `tailscale0` atau interface tunnel yang sesuai pada perangkat.

## 12. Keamanan

- SSH BFU memberikan **root shell**. Siapa pun yang memegang private client key yang diizinkan dapat memperoleh akses root ketika SSH BFU aktif.
- Tambahkan hanya public key perangkat/PC yang dipercaya. Jangan pernah menyalin private key ke HP, repo, log, atau tiket dukungan.
- Lindungi private host key `/data/adb/tailscale_adb/ssh/host_ed25519`; jangan membagikannya.
- ADB dan SSH dibatasi oleh firewall ke interface/rentang Tailscale, tetapi tetap perlakukan akses tailnet sebagai akses administratif sensitif.
- Gunakan kontrol akses Tailscale yang sesuai dan jangan membuka port ADB/SSH langsung ke internet.
- Password authentication dan TCP forwarding Dropbear BFU dinonaktifkan. Ini tidak mengurangi tingginya hak akses root dari key yang sah.
- Simpan backup konfigurasi dan key secara terenkripsi di lokasi tepercaya.

## 13. Update dan penghapusan

**Update:** pasang ZIP versi baru melalui Manager/CLI, periksa hasil instalasi, lalu reboot untuk menerapkan direktori update. Modul mempertahankan `/data/adb/tailscale_adb` sehingga konfigurasi ADB, SSH, authorized key, dan host key tidak perlu dibuat ulang saat update normal.

**Uninstall:** skrip uninstall modul menghentikan SSH BFU, melepas firewall SSH, menonaktifkan ADB TCP, serta membersihkan chain firewall milik modul. Direktori `/data/adb/tailscale_adb` sengaja dipertahankan agar konfigurasi dan key tidak hilang jika modul dipasang kembali.

Jika memang ingin menghapus data persisten, lakukan hanya setelah modul dilepas dan setelah memastikan backup tidak lagi diperlukan. Direktori tersebut berisi private host key dan public key yang diberi otorisasi.

## 14. Status pengujian

Build `v2.0.0-dev.3` telah diuji pada perangkat ARM64 Xiaomi 2201116SG dengan MidoriSU dan TailDroid:

- ADB TCP `5555` aktif melalui Tailscale dalam keadaan BFU.
- Dropbear SSH `8022` aktif dalam keadaan BFU dan berhasil menerima Ed25519 key, menghasilkan root shell.
- Host fingerprint Dropbear diverifikasi melalui ADB.
- Setelah unlock, supervisor BFU melaporkan `ssh_ce_unlocked=1`, `ssh_running=0`, dan firewall SSH tidak aktif.
- Termux OpenSSH kemudian terdeteksi listening pada port `8022` melalui skrip Termux:Boot.

Hasil ini merupakan catatan pengujian pada perangkat tersebut, bukan jaminan kompatibilitas untuk setiap perangkat, kernel, ROM, root manager, atau versi Android.
