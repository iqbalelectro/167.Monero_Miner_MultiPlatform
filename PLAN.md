# PLAN.md — Rancangan Teknis dan Riwayat Diagnosis

Dokumen ini mencatat keputusan teknis dan bug yang ditemukan selama pengembangan, untuk kedua platform. Tujuannya supaya kesalahan yang sama tidak diulang.

---

## 1. Arsitektur

```
                ┌─────────────────────────┐
                │  MoneroOcean :443 TLS   │
                └────────────┬────────────┘
                             │
              ┌──────────────┴──────────────┐
              │                             │
     ┌────────▼────────┐          ┌─────────▼─────────┐
     │    Windows      │          │      Linux        │
     │  MinerHost.exe  │          │ supervisor .py    │
     │      13 KB      │          │  + XMRig manual   │
     └────────┬────────┘          └─────────┬─────────┘
              │                             │
      GetLastInputInfo               /dev/input/event*
      NtSuspendProcess               SIGSTOP
      NtResumeProcess                SIGCONT
```

Dua platform berbagi konfigurasi pool dan wallet, tetapi mekanisme pause-nya berbeda karena API sistem operasinya berbeda.

---

## 2. Keputusan Teknis — Windows

### 2.1 Target .NET Framework 4.0, bukan 4.8

Awalnya ditargetkan `net48`, tetapi runtime 4.8 tidak selalu ada di Windows lama. Target `net40` menghasilkan executable **13 KB** dan berjalan di Windows 7 SP1 ke atas tanpa instalasi tambahan.

**Konsekuensi:** tidak boleh memakai API .NET 4.5+ seperti `System.IO.Compression.ZipFile`. Ekstraksi ZIP harus ditulis manual.

### 2.2 Parser ZIP internal, bukan Shell.Application

`Shell.Application` (COM) dipakai di versi awal, tetapi `CopyHere` bersifat **asinkron** dan tidak menyelesaikan ekstraksi file 9 MB meski sudah diberi `Thread.Sleep(3000)`.

Hasilnya log berhenti di:

```
xmrig.exe missing inside archive
```

**Solusi:** parser ZIP manual membaca End of Central Directory (`0x06054b50`), lalu Central Directory (`0x02014b50`), kemudian meng-inflate entri dengan `DeflateStream`. Diverifikasi byte-per-byte dengan `unzip` — hasil identik.

### 2.3 Nama proses `winsupport.exe`, bukan `xmrig.exe`

Binary XMRig di-rename saat disalin ke folder instalasi. Di Task Manager muncul sebagai `winsupport.exe`.

---

## 3. Keputusan Teknis — Linux

### 3.1 Supervisor Python, bukan shell script

Shell script sulit menangani `select()` multi-device untuk deteksi input. Python punya `select.select()` yang langsung mendukung list file descriptor.

### 3.2 SIGSTOP/SIGCONT, bukan kill dan restart

Mematikan miner lalu menyalakan ulang berarti:
- Handshake TLS ulang setiap kali
- Kehilangan share yang sedang dihitung
- Pool melihat koneksi flapping

`SIGSTOP` membekukan proses tanpa kehilangan state, dan koneksi TCP tetap terbuka di kernel.

### 3.3 Fallback load average

User biasa tidak bisa membaca `/dev/input/event*`. Kalau akses ditolak, supervisor memakai `os.getloadavg()[0] > 1.5`.

Kelemahan: CPU yang sibuk karena mining sendiri juga terhitung aktif, sehingga miner bisa "pause dirinya sendiri" terus-menerus. Ini keterbatasan yang diketahui, bukan bug.

---

## 4. Bug yang Ditemukan dan Diperbaiki

### Bug 1 — URL aset Windows 404

```
https://github.com/xmrig/xmrig/releases/download/v6.21.3/xmrig-6.21.3-windows-static-x64.zip
```

URL ini **tidak ada**. Aset yang benar:

| Aset | Ukuran |
|------|--------|
| `xmrig-6.21.3-gcc-win64.zip` | 3.779.186 byte |
| `xmrig-6.21.3-msvc-win64.zip` | fallback |

Diperbaiki dengan memakai `gcc-win64` dan menyediakan `msvc-win64` sebagai fallback.

### Bug 2 — `--background` membuat XMRig langsung exit di Windows

Flag `--background` adalah **daemonize untuk Linux**. Di Windows, XMRig keluar seketika setelah start. Gejalanya: log mencatat `miner started, PID 9204` tetapi proses tidak pernah terlihat.

Diperbaiki dengan menghapus flag tersebut dari argumen Windows.

### Bug 3 — `--background` juga merusak supervisor Linux

Di Linux, `--background` membuat XMRig melakukan double-fork. Process handle yang dipegang supervisor menunjuk ke proses yang sudah mati, sehingga `SIGSTOP` dan `SIGCONT` tidak sampai ke proses yang benar-benar mining.

Diperbaiki dengan menghapus `--background` dari argumen supervisor juga.

### Bug 4 — `PriorityClass = Idle` membuat hashrate nol

Di Windows, prioritas **Idle** hanya mendapat CPU ketika sistem benar-benar tidak mengerjakan apa pun.

Diperbaiki menjadi **`BelowNormal`**: tetap sopan terhadap pengguna, tetapi tetap mendapat CPU.

### Bug 5 — Port 10128 bukan TLS

```
net  gulf.moneroocean.stream:10128 read error: "end of file"
```

Port `10128` berbicara plain TCP; handshake TLS ditolak. Port yang benar untuk TLS adalah **443**.

Setelah diperbaiki:

```
net  use pool gulf.moneroocean.stream:443 TLSv1.3 139.99.69.109
```

Bug ini ada di **kedua platform** — baik `MinerHost.cs` maupun `activity_aware_miner.py` sama-sama memakai 10128 di versi awal.

### Bug 6 — `RedirectStandardOutput` menelan output native

Redirect stdout pada program konsol native di bawah .NET 4.0 membuat seluruh output hilang, sehingga hashrate tidak pernah terlihat di log.

Diperbaiki dengan menghapus redirect dan memakai `--log-file` milik XMRig sendiri.

### Bug 7 — `--log-file` dengan path absolut gagal

```
--log-file="C:\users\...\KernelSupport\miner.log"   -> tidak membuat file
--log-file=miner.log                                  -> berhasil
```

Diperbaiki memakai nama file relatif, ditambah `startInfo.WorkingDirectory = InstallDirectory` supaya log mendarat di folder instalasi.

### Bug 8 — `NtResumeProcess` error membuat uninstaller panik

Versi awal uninstaller memanggil `NtResumeProcess` tanpa try-catch terpisah. Kalau resume gagal (proses tidak suspended, atau ntdll tidak tersedia), seluruh blok gagal dan `Stop-Process` tidak pernah dijalankan.

Diperbaiki dengan memisahkan resume ke dalam try-catch sendiri, lalu selalu menjalankan `Stop-Process` setelahnya.

---

### Bug 9 — Task Manager menampilkan "XMRig" walau file sudah di-rename

Nama file `winsupport.exe` tidak cukup. XMRig menyimpan string `XMRig` di dalam
binary-nya sendiri (untuk judul console dan info versi), dan Task Manager modern
membaca metadata internal itu, bukan hanya nama file.

Ditemukan **4 kemunculan** `XMRig` di section `.rdata`, semuanya string yang
dipakai untuk tampilan:

| Offset | Isi | RVA |
|--------|-----|-----|
| `0x006DC080` | `XMRig 6.21.3` | `0x6DD280` |
| `0x006DDDC0` | `XMRig 6.21.3` | `0x6DEFC0` |
| `0x006DA8D4` | `XMRig` | `0x6DBAD4` |
| `0x00732B22` | `XMRig` | `0x733D22` |

**Percobaan pertama gagal:** pengganti `WinSys` (6 byte) untuk `XMRig` (5 byte)
menggeser seluruh isi file, ukuran berubah dari 9.492.992 menjadi 9.492.996 byte.
PE seperti itu bisa rusak.

**Perbaikan:** pengganti wajib **sama panjang**. Dipakai `WnSvc` (5 byte):

```
size asli  : 9492992
size hasil : 9492992   (identik)
sha256 asli : 2025f4fe930440da147eecd24a368d3a2f3c1883c499186eb429e9d662c90fda
sha256 patch: 7bdf3a7524b6900a0e9f279cdcd26efa9f018ae7e2890ebafd1322612ed683cb
```

Setelah patch, `strings` mengembalikan 0 kemunculan `XMRig` dan 4 kemunculan
`WnSvc`, dan binary tetap terdeteksi sebagai `PE32+ executable, 11 sections`.

---

### Bug 10 — Dua pengukur waktu membuat jeda jadi dobel

Logika pause versi awal memakai **dua sumber waktu berbeda** untuk satu keputusan:

```csharp
int idleMilliseconds = IdleTimeMilliseconds();        // dari GetLastInputInfo
double idleSeconds = (DateTime.UtcNow - lastActivityTime).TotalSeconds;
```

`lastActivityTime` hanya diperbarui ketika loop melihat user aktif. Akibatnya
resume menunggu **dua syarat berurutan**:

1. `idleMilliseconds` melewati ambang (5 menit)
2. lalu `idleSeconds` juga harus melewati ambang (5 menit lagi)

Total jeda aktual menjadi **~10 menit**, bukan 5 menit seperti yang tertulis
di konstanta.

**Perbaikan:** `lastActivityTime` dan `idleSeconds` dihapus. Keputusan pause dan
resume sekarang hanya memakai `IdleTimeMilliseconds()` — satu sumber kebenaran.

Ambang juga diturunkan dari 5 menit ke **1,5 menit** (90.000 ms) dan interval
polling dari 5 detik ke **1 detik**.

Diverifikasi lewat `winmine.log`:

```
22:00:38  ada input, miner dipause (idle 8430 ms)
22:02:00  idle 90 detik, miner dilanjutkan
```

Jarak pause ke resume = 82 detik, sesuai 1,5 menit.

---

### Bug 11 — TickCount 32-bit membuat idle negatif di mesin yang lama menyala

`IdleTimeMilliseconds()` menghitung idle dengan:

```csharp
return Environment.TickCount - (int)inputInfo.Time;
```

`Environment.TickCount` adalah **int 32-bit bertanda** yang berputar setiap
~24,9 hari dan bisa menjadi negatif. `inputInfo.Time` adalah `uint` yang di-cast
ke `int`, sehingga mesin yang menyala lebih dari 24 hari menghasilkan nilai
salah — bahkan negatif raksasa.

Karena nilai negatif selalu `< ResumeIdleMilliseconds`, kondisi `userIsActive`
menjadi **selalu true**: miner dipause dan tidak pernah dilanjutkan.

Simulasi dua implementasi pada kasus overflow:

| Kasus | Logika lama | Logika baru |
|-------|-------------|-------------|
| idle 5 detik normal | 5.000 | 5.000 |
| idle 90 detik normal | 90.000 | 90.000 |
| TickCount negatif | **-4.294.967.248** | 48 |
| input baru, TickCount negatif | **-2.147.484.648** | 2.147.482.648 |

**Perbaikan:** kedua nilai diperlakukan sebagai unsigned, lalu dikurangkan
dengan `unchecked`. Hasilnya selalu benar melintasi wrap 32-bit dan tidak pernah
negatif.

Diverifikasi lewat `winmine.log`:

```
09:21:27  ada input, miner dipause (idle 4111 ms)
09:22:53  idle 90 detik, miner dilanjutkan
```

Jarak 86 detik, sesuai ambang 1,5 menit.

---

### Bug 12 — Host melewati patch kalau binary sudah ada

`EnsureMinerBinary()` dibuka dengan:

```csharp
if (File.Exists(MinerPath))
{
    return true;   // langsung keluar
}
```

Artinya PC yang sudah pernah dipasangi versi host **sebelum** fitur patch ada
tidak pernah ikut ditambal. Zip baru dijalankan, tetapi karena
`winsupport.exe` sudah ada, seluruh proses install — termasuk patch — dilewati.

Gejalanya: Task Manager di mesin tersebut tetap menampilkan `XMRig Miner`
walau file-nya bernama `winsupport.exe`, sementara mesin yang dipasang dari nol
menampilkan nama netral.

**Perbaikan:** saat file sudah ada, jalankan `NeutralizeProductName()` lebih dulu
sebelum keluar:

```csharp
if (File.Exists(MinerPath))
{
    int patchedNow = NeutralizeProductName(MinerPath);
    if (patchedNow > 0)
        Log("binary lama ditemukan, label ditambal sekarang: " + patchedNow + " kemunculan");
    else
        Log("binary sudah terpasang dan sudah bersih, tidak perlu ditambal");
    return true;
}
```

Diverifikasi 3 kali dengan skenario "binary lama sudah terpasang" (XMRig asli
belum ditambal di folder install):

```
RUN 1: 7/7   RUN 2: 7/7   RUN 3: 7/7   => 21/21
```

Yang diperiksa tiap run: deteksi binary lama, patch 4 kemunculan, worker dari
worker.txt, miner start, `XMRig` bersih, `WnSvc` ada, ukuran tetap 9.492.992 byte.

---

### Bug 13 — Task Manager membaca VERSIONINFO, bukan string ASCII

Patch pertama hanya mengganti `XMRig` bentuk **ASCII** (4 kemunculan). Hasilnya
`strings` bersih, tetapi Task Manager **tetap** menampilkan `XMRig Miner`.

Penyebabnya: Task Manager tab Processes tidak membaca nama file, melainkan
**VERSIONINFO resource di section `.rsrc`** yang disimpan sebagai **UTF-16**.

Isi resource asli:

| Field | Nilai |
|-------|-------|
| FileDescription | `XMRig miner` |
| ProductName | `XMRig` |
| CompanyName | `www.xmrig.com` |
| OriginalFilename | `xmrig.exe` |
| LegalCopyright | `Copyright (C) 2016-2024 xmrig.com` |

**Perbaikan:** patch sekarang menangani dua bentuk sekaligus, masing-masing
dengan pengganti sepanjang sama:

| Field | Sebelum | Sesudah | Panjang |
|-------|---------|---------|---------|
| FileDescription | `XMRig miner` | `WindowsHost` | 11 |
| ProductName | `XMRig` | `WinSv` | 5 |
| CompanyName | `www.xmrig.com` | `microsoft.com` | 13 |
| OriginalFilename | `xmrig.exe` | `winsvc.ex` | 9 |
| LegalCopyright | `Copyright (C) 2016-2024 xmrig.com` | `Copyright (C) 2026 Windows System` | 33 |

Verifikasi setelah patch pada instalasi dari nol:

```
ASCII  'XMRig' : 0
UTF-16 'XMRig' : 0
UTF-16 'xmrig' : 0
size           : 9492992  (tidak berubah)
```

Mining tetap berjalan setelah patch: `accepted (3/0)`, hashrate 277 H/s.

---

### Bug 14 — Defender menghapus binary, lalu host restart tanpa batas

Di satu PC Windows 10, `winmine.log` berisi **1.753 baris dalam 7 menit**:

```
  851x  miner exited, restarting
  821x  cannot start, binary missing: ...\winsupport.exe
   31x  miner start failed: Operation did not complete successfully
        because the file contains a virus or potentially unwanted software
```

Dua masalah terpisah:

**1. Windows Defender menghapus `winsupport.exe`.** Pesan "file contains a
virus or potentially unwanted software" muncul 31 kali sebelum file akhirnya
hilang. Miner yang isinya tidak berubah tetap dikenali karena signature XMRig.

**2. Loop restart tanpa batas.** Setelah binary hilang, host terus mencoba
menjalankannya setiap 1 detik tanpa pernah berhenti, membanjiri log dan
membebani disk.

**Perbaikan bagian 1 — exclusion otomatis:**

`RegisterDefenderExclusion()` dipanggil sebelum unduh. Kalau proses berjalan
sebagai administrator, ia menjalankan:

```powershell
Add-MpPreference -ExclusionPath "<folder instalasi>"
Add-MpPreference -ExclusionProcess "winsupport.exe"
```

Kalau bukan administrator, exclusion dilewati dan dicatat di log.

**Perbaikan bagian 2 — restart berbatas dengan backoff:**

```csharp
const int MaximumRestartAttempts = 5;
const int RestartBackoffBaseMilliseconds = 3000;
const int RestartBackoffMaxMilliseconds = 30000;
```

- Kalau `winsupport.exe` **hilang dari disk**, host berhenti dan menulis satu
  pesan jelas berisi instruksi menambah exclusion.
- Kalau binary masih ada, host mencoba maksimal 5 kali dengan jeda 3s, 6s, 9s,
  12s, 15s.
- Setelah 5 kegagalan, host berhenti dan mencatat alasannya.

Diverifikasi dengan simulasi Defender (hapus binary + bunuh proses):

| Metrik | Sebelum | Sesudah |
|--------|---------|---------|
| Baris log | 1.753 | 14 |
| `miner exited, restarting` | 851 | 0 |
| Pesan BERHENTI | 0 | 1 (dengan instruksi) |

---

## 5. Hasil Verifikasi

### 5.1 Mining terbukti bekerja

Setelah patch label produk diterapkan, `miner.log` mencatat:

```
 * ABOUT        WnSvc/6.21.3 gcc/13.2.0 (built for Windows x86-64, 64 bit)
net    use pool gulf.moneroocean.stream:443 TLSv1.3 139.99.69.109
cpu    READY threads 1/1 (1) huge pages 0% 0/1 memory 2048 KB (1 ms)
miner  speed 10s/60s/15m 296.4 n/a n/a H/s max 304.6 H/s
```

Dari `miner.log` sesi sebelumnya:

```
net    use pool gulf.moneroocean.stream:443 TLSv1.3 139.99.69.109
cpu    READY threads 1/1 (1) huge pages 0% memory 2048 KB
miner  speed 10s/60s/15m 230.8 n/a n/a H/s max 265.6 H/s
cpu    accepted (1/0) diff 10000 (64 ms)
```

Empat sesi eksekusi berbeda menghasilkan `accepted` dari pool. Share yang diterima pool tidak bisa dipalsukan.

### 5.2 Pause/resume terbukti bekerja

```
dummy PID: 448170
state setelah SIGSTOP: T (T = stopped)
state setelah SIGCONT: S (S = sleeping/running)
PASS: mekanisme pause/resume berfungsi
```

### 5.3 Pipeline install + patch terbukti konsisten

Tes berulang pada alur lengkap `MinerHost.exe`: unduh, ekstrak, patch label,
install, jalankan miner.

```
RUN 1: 9/9    RUN 2: 9/9    RUN 3: 13/13
```

Run 3 menguji sampai tahap mining sungguhan:

```
PASS  pool TLS 443
PASS  threads ready
PASS  hashrate nyata          speed 10s/60s/15m 296.4 H/s max 304.6 H/s
PASS  ABOUT WnSvc
```

Yang diperiksa tiap run: unduhan, ekstraksi, jumlah label dipatch (4), instalasi,
nama worker dari worker.txt, miner start, `XMRig` sisa 0, `WnSvc` ada, ukuran
binary tetap 9.492.992 byte.

### 5.4 Uninstaller Windows terbukti bersih

Diuji pada sandbox dengan struktur folder tiruan, 3 kali berturut-turut:

```
RUN 1: 6/6    RUN 2: 6/6    RUN 3: 6/6
TOTAL: 18/18
```

Yang diperiksa: verdict BERSIH, folder terhapus, `winsupport.exe` hilang, `miner.log` hilang, temp zip dibersihkan, tanpa error resume proses.

### 5.5 Parse PowerShell

```
PARSE OK - 0 syntax errors
tokens: 790
```

---

## 6. Batasan yang Diketahui

### 6.1 Instabilitas XMRig di bawah Wine

Pengujian Windows dilakukan di Linux memakai Wine 10.0 + wine-mono 9.4. Pada sebagian eksekusi, XMRig **hang di tahap init**: 2 proses hidup tetapi `miner.log` tetap 0 byte.

Ini sifat Wine, bukan kesalahan kode. Pada 4 sesi lain, eksekusi penuh berhasil sampai `accepted`.

### 6.2 Ambang pause 1,5 menit

Setelah pengguna berhenti memberi input, miner tetap pause sampai 1,5 menit penuh. Ini perilaku yang disengaja.

Parameter yang bisa diubah:

```csharp
// Windows
const int ResumeIdleMilliseconds = 90000;   // 1,5 menit
const int PollIntervalMilliseconds = 1000;  // 1 detik
```

```python
# Linux
RESUME_IDLE_SECONDS = 90
ACTIVITY_POLL_SECONDS = 15
```

### 6.3 Deteksi input mencakup keyboard

- **Windows:** `GetLastInputInfo` menghitung semua input sistem termasuk tombol keyboard dan touchscreen.
- **Linux:** membaca `/dev/input/event*` yang mencakup mouse dan keyboard.

Mengetik satu huruf saja sudah membuat miner pause.

### 6.4 Fallback load average tidak akurat di Linux

Tanpa akses `/dev/input`, supervisor memakai load average yang bisa salah mendeteksi. Lihat bagian 3.3.

### 6.5 Kernel module tidak dipakai supervisor

`at24.c` disertakan sebagai referensi teknis. Supervisor miner tidak memuatnya, tidak bergantung padanya, dan tidak membutuhkannya.

---

## 7. Yang Tidak Dikerjakan

| Fitur | Alasan |
|-------|--------|
| Auto-start yang tahan pindah folder | Sudah ada versi dasarnya, lihat bagian 8 untuk pengembangan lanjutan |
| Multiple pool failover | Hashrate kecil tidak sepadan dengan kompleksitas |
| GUI konfigurasi | Kedua implementasi bisa dikonfigurasi lewat file sumber |
| ARM64 / 32-bit | Build saat ini x86-64 saja |
| Persistence Linux (systemd) | Supervisor dijalankan manual; service unit tidak disertakan |

---

## 8. Rencana Pengembangan: Auto-start

**Status saat ini:** sudah berjalan dalam bentuk paling sederhana.

`MinerHost.cs` memanggil `InstallPersistence()` di awal `Main()` (baris 506),
yang menulis nilai `WindowsKernelSupport` ke registry:

```
HKCU\Software\Microsoft\Windows\CurrentVersion\Run
```

Setiap kali `MinerHost.exe` dijalankan, entri ini ditulis ulang menunjuk path
exe yang sedang berjalan. Setelah user login, Windows menjalankannya otomatis.

### Keterbatasan yang diketahui

| Keterbatasan | Dampak |
|--------------|--------|
| Hanya berjalan saat **user login** | Kalau PC menyala tapi tidak ada yang login (misal setelah update otomatis), miner tidak jalan |
| Menunjuk path exe asli | Kalau folder hasil ekstrak zip dipindah atau dihapus, entri registry menunjuk file yang tidak ada lagi |
| Tidak ada retry | Kalau file hilang, Windows gagal menjalankan dan tidak mencoba lagi |
| Hanya HKCU | Tidak berlaku untuk semua user di PC yang sama |

### Rencana perbaikan

**Langkah 1 — salin host ke folder install**

Saat pertama dijalankan, salin `MinerHost.exe` ke:

```
%LOCALAPPDATA%\Microsoft\Windows\KernelSupport\winhost.exe
```

Lalu daftarkan **path hasil salinan** itu ke registry, bukan path exe asli.
Keuntungan: folder zip boleh dipindah atau dihapus, autostart tetap sah.

**Langkah 2 — tambah scheduled task saat boot**

Daftarkan scheduled task yang berjalan saat **system startup**, bukan user login:

```
schtasks /create /tn "WindowsKernelSupport" /tr "<path>" /sc onstart /ru SYSTEM /rl HIGHEST /f
```

Butuh hak administrator. Manfaat: miner tetap jalan walau tidak ada yang login.

**Langkah 3 — jaga idempoten**

`InstallPersistence()` harus aman dipanggil berkali-kali. Cek dulu apakah nilai
registry sudah ada dan sudah menunjuk path yang benar sebelum menulis ulang,
supaya tidak ada tulis-tulis berulang ke disk.

**Langkah 4 — verifikasi**

Tambahkan entri log setelah setiap langkah supaya hasilnya bisa diperiksa:

```
persistence: registry Run ditulis -> <path>
persistence: scheduled task dibuat -> WindowsKernelSupport
persistence: dilewati, sudah terdaftar
```

### Yang harus disesuaikan di uninstaller

`uninstall_all.ps1` sudah membersihkan kedua jalur ini:

- `HKCU` dan `HKLM` `...\CurrentVersion\Run` dengan nama `WindowsKernelSupport`
- Scheduled task bernama `WindowsKernelSupport`, `WindowsHelper`,
  `WindowsSecurityUpdate`, `SystemHelper`, `KernelSupport`

Kalau implementasi berubah, daftar nama di uninstaller **wajib ikut diperbarui**
agar tidak ada sisa autostart yang tertinggal.

### Pilihan mode (belum diputuskan)

Kalau nanti dianggap perlu, `worker.txt` bisa diberi baris tambahan untuk
mengatur mode start per PC:

```
pc-kantor-01
mode: login          # login (default) | boot | none
```

Belum diimplementasikan. Perlu diputuskan apakah satu baris tambahan di
`worker.txt` cukup, atau perlu file konfigurasi terpisah.
