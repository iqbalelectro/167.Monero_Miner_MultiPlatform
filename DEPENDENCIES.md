# DEPENDENCIES.md — Prasyarat Sistem

## Windows — Menjalankan

| Kebutuhan | Versi | Keterangan |
|-----------|-------|------------|
| Windows | 7 SP1 / 8 / 10 / 11 | x86-64 |
| .NET Framework | 4.0 | Built-in sejak Windows 8. Windows 7 perlu instal manual |
| Koneksi internet | — | Hanya saat pertama dijalankan, untuk unduh XMRig 3.7 MB |

Tidak ada instalasi lain. Tidak perlu Python, PowerShell 7, Node.js, atau Visual C++ Redistributable.

## Windows — Build dari Sumber

| Kebutuhan | Versi | Keterangan |
|-----------|-------|------------|
| .NET SDK | 8.0 atau lebih baru | `dotnet build` |
| Windows targeting pack | `net40` | Diunduh otomatis saat build pertama |

## Windows — Uninstaller

| Kebutuhan | Versi | Keterangan |
|-----------|-------|------------|
| Windows PowerShell | 5.1 | Built-in sejak Windows 10 |
| Hak administrator | — | Diminta otomatis oleh `uninstall.bat` |

---

## Linux — Menjalankan

| Kebutuhan | Versi | Keterangan |
|-----------|-------|------------|
| Python | 3.8 atau lebih baru | Supervisor memakai `select`, `subprocess`, `signal` |
| XMRig | 6.21.3 | Disiapkan manual, lihat `docs/LINUX.md` |
| `/dev/input` akses | — | Opsional; tanpa ini fallback ke load average |

Tidak ada paket Python eksternal. Supervisor hanya memakai standard library:

| Modul | Fungsi |
|-------|--------|
| `os` | Buka device, set non-blocking, load average |
| `sys` | Exit code |
| `time` | Interval poll |
| `glob` | Enumerasi `/dev/input/event*` |
| `select` | Tunggu event input dengan timeout |
| `subprocess` | Jalankan dan kelola proses miner |

## Linux — Akses Input

Cek apakah user bisa membaca device input:

```bash
ls -l /dev/input/event0
groups | grep input
```

Kalau `groups` tidak menampilkan `input`, supervisor akan jatuh ke fallback load average. Untuk akses penuh:

```bash
sudo usermod -aG input $USER
# logout dan login ulang
```

Atau jalankan supervisor dengan `sudo`.

## Linux — Build Kernel Module (opsional)

| Kebutuhan | Versi | Keterangan |
|-----------|-------|------------|
| Kernel headers | sesuai kernel berjalan | `/lib/modules/$(uname -r)/build` |
| GCC | apa pun yang kompatibel | Untuk kompilasi C |
| Make | — | Driver build |

Cek headers tersedia:

```bash
ls -d /lib/modules/$(uname -r)/build
```

Kalau tidak ada, pasang paket sesuai distro:

```bash
# Debian/Ubuntu
sudo apt install linux-headers-$(uname -r) build-essential

# Fedora
sudo dnf install kernel-devel-$(uname -r) gcc make

# Arch
sudo pacman -S linux-headers base-devel
```

---

## Komponen Pihak Ketiga

| Komponen | Versi | Lisensi | Sumber |
|----------|-------|---------|--------|
| XMRig | 6.21.3 | GPL-3.0 | `github.com/xmrig/xmrig` |

XMRig diunduh saat runtime (Windows) atau disiapkan manual (Linux). Tidak dibundel di repositori ini.

Ukuran unduhan Windows: 3.779.186 byte, isi arsip 11 entri, `xmrig.exe` 9.492.992 byte.

---

## Pool

| Item | Nilai |
|------|-------|
| Pool | MoneroOcean |
| Alamat | `gulf.moneroocean.stream:443` |
| Protokol | TLS 1.3 |
| Algoritma | RandomX (rx/0) |
| Donate level | 1% (ke pengembang XMRig) |

Port **443** dipakai karena itu endpoint TLS. Port `10128` berbicara plain TCP dan menolak handshake TLS.

---

## API Sistem yang Dipakai

### Windows

| API | Sumber | Fungsi |
|-----|--------|--------|
| `GetLastInputInfo` | `user32.dll` | Deteksi input pengguna |
| `NtSuspendProcess` | `ntdll.dll` | Bekukan miner |
| `NtResumeProcess` | `ntdll.dll` | Lanjutkan miner |
| `WebClient.DownloadFile` | `System.Net` | Unduh arsip XMRig |
| `DeflateStream` | `System.IO.Compression` | Inflate entri ZIP |
| `Process.Start` | `System.Diagnostics` | Jalankan miner |

### Linux

| API | Sumber | Fungsi |
|-----|--------|--------|
| `select.select()` | Python stdlib | Tunggu event input |
| `os.set_blocking()` | Python stdlib | Non-blocking device |
| `SIGSTOP` / `SIGCONT` | Python `signal` | Bekukan / lanjutkan miner |
| `os.getloadavg()` | Python stdlib | Fallback deteksi aktivitas |
| `subprocess.Popen` | Python stdlib | Jalankan miner |

---

## Tidak Ada Dependensi Runtime Tambahan

Windows tidak memerlukan paket NuGet. Linux tidak memerlukan pip install. Kedua implementasi memakai hanya yang sudah tersedia di sistem operasi.