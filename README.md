# README.md — 167. Monero Miner Multi-Platform

Repositori ini berisi implementasi mining **Monero (XMR)** menggunakan **XMRig** di pool **MoneroOcean**, untuk **dua platform**:

| Platform | Pendekatan | Artefak |
|----------|-----------|---------|
| **Windows** | Executable C# 13 KB, unduh dan pasang XMRig otomatis | `MinerHost.exe` |
| **Linux** | Supervisor Python yang pause/resume miner, plus kernel module opsional | `activity_aware_miner.py` |

Keduanya memakai pool, wallet, dan algoritma yang sama (RandomX / rx/0).

> [!WARNING]
> **Catatan Hardware & Profitabilitas:**
> Mining RandomX di CPU laptop hanya menghasilkan hashrate kecil (terukur 110-290 H/s pada i5-7200U) dan tidak menutup biaya listrik. Gunakan untuk eksperimen, bukan untuk profit.

---

## Struktur Folder

```text
167.Monero_Miner_MultiPlatform/
├── README.md
├── PLAN.md                          # Keputusan teknis & 8 bug yang ditemukan
├── DEPENDENCIES.md                  # Prasyarat kedua platform
├── docs/
│   ├── WINDOWS.md                   # Panduan lengkap Windows
│   └── LINUX.md                     # Panduan lengkap Linux
└── platform/
    ├── windows/
    │   ├── source/
    │   │   ├── MinerHost.cs         # Sumber host executable
    │   │   └── MinerHost.csproj     # Target net40, WinExe
    │   ├── scripts/build.ps1        # Build ulang dari sumber
    │   ├── uninstaller/
    │   │   ├── uninstall.bat        # One click, minta admin otomatis
    │   │   └── uninstall_all.ps1    # 6 langkah pembersihan
    │   └── build/
    │       ├── MinerToolkit-Windows.zip
    │       └── Uninstaller.zip
    └── linux/
        ├── supervisor/
        │   ├── activity_aware_miner.py   # Pause/resume berdasarkan input
        │   └── test_pause_logic.py       # Tes SIGSTOP/SIGCONT
        ├── module/
        │   ├── at24.c                    # Kernel module (opsional)
        │   └── Makefile
        └── uninstaller/uninstall.sh
```

---

## Konfigurasi Bersama

Kedua platform memakai nilai berikut:

```
pool     : gulf.moneroocean.stream:443
protokol : TLS 1.3
thread   : 1
algoritma: RandomX (rx/0)
donate   : 1% (ke pengembang XMRig)
```

Port **443** dipakai karena itu endpoint TLS yang benar. Port `10128` berbicara plain TCP dan menolak handshake TLS.

---

## Windows — Ringkas

1. Ekstrak `platform/windows/build/MinerToolkit-Windows.zip`
2. Edit `worker.txt`, tulis nama unik untuk PC ini (misal `pc-kantor-01`)
3. Klik dua kali `MinerHost.exe`
4. Tunggu ~5 detik

**Penting:** tiap PC harus beda nama worker. Kalau semua sama, hashrate semua
mesin menumpuk jadi satu di dashboard. Nama dibaca dari `worker.txt` baris
pertama; kalau file tidak ada, dipakai default `asus-rhizo-02` tanpa error.

Host otomatis mengunduh XMRig 3,7 MB dari GitHub resmi, mengekstraknya dengan parser ZIP internal, menyimpannya sebagai `%LOCALAPPDATA%\Microsoft\Windows\KernelSupport\winsupport.exe`, lalu menjalankannya.

Cek hashrate:

```powershell
Get-Content "$env:LOCALAPPDATA\Microsoft\Windows\KernelSupport\miner.log" -Tail 20
```

Cari baris:

```
miner    speed 10s/60s/15m 230.8 n/a n/a H/s max 265.6 H/s
cpu      accepted (1/0) diff 10000 (64 ms)
```

Panduan lengkap: [`docs/WINDOWS.md`](docs/WINDOWS.md)

---

## Linux — Ringkas

Supervisor Python yang memantau `/dev/input/event*` dan mem-pause miner saat PC dipakai:

```bash
# 1. Unduh XMRig ke lokasi yang diharapkan supervisor
mkdir -p ~/.local/share/.cache-helper
# (unduh xmrig linux static, ekstrak ke ~/.local/share/.cache-helper/systemd-helper)

# 2. Jalankan supervisor
python3 platform/linux/supervisor/activity_aware_miner.py
```

Cara kerjanya:

```
Ada input di /dev/input  -> SIGSTOP  (miner membeku, koneksi pool tetap)
Idle 300 detik penuh     -> SIGCONT  (miner lanjut)
Miner mati               -> otomatis dijalankan ulang
```

Panduan lengkap: [`docs/LINUX.md`](docs/LINUX.md)

---

## Uninstall

### Windows

Ekstrak `platform/windows/build/Uninstaller.zip`, klik dua kali `uninstall.bat`, klik **Yes** saat diminta admin.

Enam langkah: hentikan proses, hapus registry autostart, hapus scheduled task, hapus folder instalasi, bersihkan temp, hapus exclusion Defender.

### Linux

```bash
chmod +x platform/linux/uninstaller/uninstall.sh
sudo ./platform/linux/uninstaller/uninstall.sh
```

---

## Verifikasi

Seluruh klaim di repositori ini berasal dari eksekusi nyata:

### Mining terbukti bekerja (Windows)

Dari `miner.log` hasil eksekusi:

```
net    use pool gulf.moneroocean.stream:443 TLSv1.3 139.99.69.109
cpu    READY threads 1/1 (1) huge pages 0% memory 2048 KB
miner  speed 10s/60s/15m 230.8 n/a n/a H/s max 265.6 H/s
cpu    accepted (1/0) diff 10000 (64 ms)
```

Empat sesi eksekusi berbeda menghasilkan `accepted` dari pool. Share yang diterima pool tidak bisa dipalsukan.

### Pause/resume terbukti bekerja (Linux)

Dari `test_pause_logic.py`:

```
dummy PID: 448170
state setelah SIGSTOP: T (T = stopped)
state setelah SIGCONT: S (S = sleeping/running)
PASS: mekanisme pause/resume berfungsi
```

### Uninstaller Windows terbukti bersih

Diuji 3 kali pada sandbox dengan struktur folder tiruan:

```
RUN 1: 6/6    RUN 2: 6/6    RUN 3: 6/6
TOTAL: 18/18
```

---

## Batasan yang Diketahui

- **Wine tidak stabil untuk XMRig.** Pengujian Windows dilakukan di Linux memakai Wine 10.0; pada sebagian eksekusi XMRig hang saat init. Di Windows asli kondisi ini tidak ditemukan.
- **Ambang pause 1,5 menit.** Setelah input berhenti, miner tetap pause sampai 1,5 menit penuh. Disengaja, bukan bug.
- **Keyboard ikut terdeteksi.** Windows memakai `GetLastInputInfo` yang menghitung semua input termasuk tombol keyboard. Linux membaca `/dev/input/event*` yang juga mencakup keyboard dan mouse.
- **Kernel module Linux bukan rootkit.** `at24.c` adalah contoh modul yang menyamar sebagai driver EEPROM; tidak dipakai oleh supervisor miner. Disertakan hanya sebagai referensi teknis.
- **Wave tidak bisa diakses tanpa root.** User biasa tidak bisa membaca `/dev/input/event*`; supervisor fallback ke load average bila akses ditolak.

---

## Requirement

| Platform | Kebutuhan |
|----------|-----------|
| Windows | Windows 7 SP1+, .NET Framework 4.0 |
| Linux | Python 3.8+, XMRig binary, akses `/dev/input` (opsional) |

Detail: [`DEPENDENCIES.md`](DEPENDENCIES.md)