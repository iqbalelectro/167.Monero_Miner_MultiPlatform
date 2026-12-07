# build.ps1 - build ulang MinerHost.exe dari sumber
# Jalankan dari folder source:  .\..\scripts\build.ps1
# Atau dari mana saja:           powershell -File build.ps1

$ErrorActionPreference = "Stop"

# Folder sumber selalu relatif terhadap lokasi skrip ini
$scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$sourceDirectory = Join-Path (Split-Path -Parent $scriptDirectory) "source"

Write-Host ""
Write-Host "=== Build MinerHost.exe ===" -ForegroundColor Cyan
Write-Host "  sumber: $sourceDirectory"

if (-not (Test-Path $sourceDirectory)) {
    Write-Host "  GAGAL: folder source tidak ditemukan" -ForegroundColor Red
    exit 1
}

# Cek dotnet tersedia sebelum mencoba build
$dotnetCommand = Get-Command dotnet -ErrorAction SilentlyContinue
if (-not $dotnetCommand) {
    Write-Host "  GAGAL: 'dotnet' tidak ditemukan di PATH" -ForegroundColor Red
    Write-Host "  Install .NET SDK 8.0 atau lebih baru: https://dot.net" -ForegroundColor Yellow
    exit 1
}

Write-Host "  dotnet: $($dotnetCommand.Source)"
Write-Host ""

Push-Location $sourceDirectory
try {
    dotnet build -c Release
    $buildExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}

if ($buildExitCode -ne 0) {
    Write-Host ""
    Write-Host "  BUILD GAGAL (exit code $buildExitCode)" -ForegroundColor Red
    exit $buildExitCode
}

$outputExecutable = Join-Path $sourceDirectory "bin\Release\net40\MinerHost.exe"

if (Test-Path $outputExecutable) {
    $outputSize = (Get-Item $outputExecutable).Length
    $outputHash = (Get-FileHash $outputExecutable -Algorithm SHA256).Hash

    Write-Host ""
    Write-Host "  BUILD BERHASIL" -ForegroundColor Green
    Write-Host "  file  : $outputExecutable"
    Write-Host "  ukuran: $outputSize byte"
    Write-Host "  sha256: $outputHash"
    Write-Host ""
    Write-Host "  Langkah berikutnya: salin ke build\MinerToolkit-Windows.zip" -ForegroundColor Cyan
} else {
    Write-Host ""
    Write-Host "  Build selesai tetapi executable tidak ditemukan di:" -ForegroundColor Red
    Write-Host "  $outputExecutable"
    exit 1
}