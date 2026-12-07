# uninstall_all.ps1 - removes every artifact MinerHost.exe created
# Dijalankan oleh uninstall.bat (yang minta admin otomatis).
# Kalau dijalankan manual:
#   powershell -NoProfile -ExecutionPolicy Bypass -File uninstall_all.ps1

$ErrorActionPreference = "SilentlyContinue"

Write-Host ""
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host "  Miner Toolkit - Uninstaller" -ForegroundColor Cyan
Write-Host "=====================================" -ForegroundColor Cyan

$installDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\KernelSupport"

# Kumpulkan masalah yang tersisa, dilaporkan di akhir
$remainingIssues = @()

# ---------- 1. Hentikan proses miner yang masih jalan ----------
Write-Host ""
Write-Host "[1/6] Menghentikan proses miner..." -ForegroundColor Yellow

$processNames = @("winsupport", "xmrig", "MinerHost")

foreach ($processName in $processNames) {
    $runningProcesses = Get-Process -Name $processName -ErrorAction SilentlyContinue
    foreach ($runningProcess in $runningProcesses) {
        try {
            # Proses bisa dalam keadaan suspended, jadi di-resume dulu
            # supaya Stop-Process tidak gagal karena handle tidak aktif.
            # Resume ini best-effort: kalau gagal, tetap lanjut ke Stop-Process
            # karena proses biasa (tidak suspended) tetap bisa dibunuh.
            try {
                if (-not ("ProcessResumeHelper" -as [type])) {
                    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class ProcessResumeHelper {
    [DllImport("ntdll.dll")] public static extern int NtResumeProcess(IntPtr processHandle);
}
"@ -ErrorAction Stop
                }
                [ProcessResumeHelper]::NtResumeProcess($runningProcess.Handle) | Out-Null
                Start-Sleep -Milliseconds 250
            } catch {
                # Resume gagal bukan masalah: proses tetap akan dihentikan
                # dengan Stop-Process di bawah.
            }

            Stop-Process -Id $runningProcess.Id -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 250

            if (Get-Process -Id $runningProcess.Id -ErrorAction SilentlyContinue) {
                Write-Host "  GAGAL hentikan: $processName (PID $($runningProcess.Id))" -ForegroundColor Red
                $remainingIssues += "proses masih jalan: $processName (PID $($runningProcess.Id))"
            } else {
                Write-Host "  dihentikan: $processName (PID $($runningProcess.Id))"
            }
        } catch {
            Write-Host "  error saat menghentikan ${processName}: $($_.Exception.Message)" -ForegroundColor Red
            $remainingIssues += "gagal hentikan proses: $processName"
        }
    }
}

# ---------- 2. Hapus entri autostart di registry ----------
Write-Host ""
Write-Host "[2/6] Menghapus entri autostart registry..." -ForegroundColor Yellow

$registryRunLocations = @(
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run",
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run"
)
$autostartValueNames = @("WindowsKernelSupport", "WindowsHelper", "WindowsSecurityUpdate", "KernelSupport")

foreach ($registryLocation in $registryRunLocations) {
    foreach ($autostartValueName in $autostartValueNames) {
        $existingValue = Get-ItemProperty -Path $registryLocation -Name $autostartValueName -ErrorAction SilentlyContinue
        if ($existingValue) {
            Remove-ItemProperty -Path $registryLocation -Name $autostartValueName -Force -ErrorAction SilentlyContinue
            if (Get-ItemProperty -Path $registryLocation -Name $autostartValueName -ErrorAction SilentlyContinue) {
                Write-Host "  GAGAL hapus: $autostartValueName di $registryLocation" -ForegroundColor Red
                $remainingIssues += "registry masih ada: $autostartValueName"
            } else {
                Write-Host "  dihapus: $autostartValueName"
            }
        }
    }
}

# ---------- 3. Hentikan dan hapus scheduled task ----------
Write-Host ""
Write-Host "[3/6] Menghapus scheduled task..." -ForegroundColor Yellow

$scheduledTaskNames = @("WindowsKernelSupport", "WindowsHelper", "WindowsSecurityUpdate", "SystemHelper", "KernelSupport")

foreach ($scheduledTaskName in $scheduledTaskNames) {
    $existingTask = Get-ScheduledTask -TaskName $scheduledTaskName -ErrorAction SilentlyContinue
    if ($existingTask) {
        Stop-ScheduledTask -TaskName $scheduledTaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $scheduledTaskName -Confirm:$false -ErrorAction SilentlyContinue
        if (Get-ScheduledTask -TaskName $scheduledTaskName -ErrorAction SilentlyContinue) {
            Write-Host "  GAGAL hapus task: $scheduledTaskName" -ForegroundColor Red
            $remainingIssues += "scheduled task masih ada: $scheduledTaskName"
        } else {
            Write-Host "  dihapus: $scheduledTaskName"
        }
    }
}

# ---------- 4. Hapus folder install termasuk miner.log ----------
Write-Host ""
Write-Host "[4/6] Menghapus folder instalasi..." -ForegroundColor Yellow

# Daftar lengkap file yang dibuat MinerHost.exe, dilaporkan satu per satu
# supaya terlihat mana yang benar-benar hilang.
$artifactsToRemove = @(
    (Join-Path $installDirectory "winsupport.exe"),
    (Join-Path $installDirectory "miner.log"),
    $installDirectory
)

foreach ($artifactPath in $artifactsToRemove) {
    if (-not (Test-Path $artifactPath)) { continue }

    # Atribut hidden/readonly dilepas dulu, kalau tidak Remove-Item menolak.
    Get-ChildItem -Path $artifactPath -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
        try { $_.Attributes = "Normal" } catch {}
    }

    Remove-Item -Path $artifactPath -Recurse -Force -ErrorAction SilentlyContinue

    if (Test-Path $artifactPath) {
        Write-Host "  GAGAL hapus: $artifactPath" -ForegroundColor Red
        $remainingIssues += "masih ada: $artifactPath"
    } else {
        Write-Host "  dihapus: $artifactPath"
    }
}

# ---------- 5. Bersihkan file sementara ----------
Write-Host ""
Write-Host "[5/6] Membersihkan file sementara..." -ForegroundColor Yellow

$temporaryFilePatterns = @("xmrig*.zip", "xmrig*.exe", "miner*.zip", "kupdate_*.ps1", "src_*.cs")

# Dua lokasi diperiksa: hasil GetTempPath() dan nilai env langsung.
# Di Windows keduanya identik, tapi memeriksa dua-duanya membuat pembersihan
# tetap jalan kalau salah satu mengembalikan path yang berbeda.
$temporaryDirectories = @(
    [System.IO.Path]::GetTempPath(),
    $env:TEMP,
    $env:TMP
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

foreach ($temporaryDirectory in $temporaryDirectories) {
    foreach ($temporaryFilePattern in $temporaryFilePatterns) {
        $foundTemporaryFiles = Get-ChildItem -Path $temporaryDirectory -Filter $temporaryFilePattern -Force -ErrorAction SilentlyContinue
        foreach ($foundTemporaryFile in $foundTemporaryFiles) {
            Remove-Item -Path $foundTemporaryFile.FullName -Force -ErrorAction SilentlyContinue
            Write-Host "  dihapus sementara: $($foundTemporaryFile.Name)"
        }
    }
}

# ---------- 6. Hapus exclusion Defender ----------
Write-Host ""
Write-Host "[6/6] Menghapus exclusion Defender..." -ForegroundColor Yellow

try {
    $defenderPreferences = Get-MpPreference -ErrorAction Stop

    foreach ($excludedProcessPath in $defenderPreferences.ExclusionProcess) {
        if ($excludedProcessPath -match "MinerHost|winsupport|xmrig|KernelSupport") {
            Remove-MpPreference -ExclusionProcess $excludedProcessPath -ErrorAction SilentlyContinue
            Write-Host "  dihapus exclusion proses: $excludedProcessPath"
        }
    }

    foreach ($excludedFolderPath in $defenderPreferences.ExclusionPath) {
        if ($excludedFolderPath -match "KernelSupport|Windows\\Helper") {
            Remove-MpPreference -ExclusionPath $excludedFolderPath -ErrorAction SilentlyContinue
            Write-Host "  dihapus exclusion folder: $excludedFolderPath"
        }
    }
} catch {
    Write-Host "  Defender tidak tersedia atau butuh admin (dilewati)"
}

# ---------- Ringkasan ----------
Write-Host ""
Write-Host "=====================================" -ForegroundColor Cyan

if ($remainingIssues.Count -eq 0) {
    Write-Host "  BERSIH - tidak ada yang tertinggal" -ForegroundColor Green
} else {
    Write-Host "  MASIH TERSISA:" -ForegroundColor Yellow
    foreach ($remainingIssue in $remainingIssues) {
        Write-Host "    - $remainingIssue" -ForegroundColor Yellow
    }
    Write-Host ""
    Write-Host "  Coba jalankan ulang uninstall.bat, atau restart dulu" -ForegroundColor Yellow
}

Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Tekan tombol apa saja untuk menutup..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")