# Self-check: verifikasi logika pause/resume dengan proses palsu
import subprocess, time, os, signal

# Proses dummy yang bisa dibekukan
dummy = subprocess.Popen(["sleep", "60"])
print("dummy PID:", dummy.pid)

# Simulasi SIGSTOP (pause)
dummy.send_signal(19)
time.sleep(0.3)
with open(f"/proc/{dummy.pid}/stat") as stat_file:
    state_after_pause = stat_file.read().split()[2]
print("state setelah SIGSTOP:", state_after_pause, "(T = stopped)")

# Simulasi SIGCONT (resume)
dummy.send_signal(18)
time.sleep(0.3)
with open(f"/proc/{dummy.pid}/stat") as stat_file:
    state_after_resume = stat_file.read().split()[2]
print("state setelah SIGCONT:", state_after_resume, "(S = sleeping/running)")

assert state_after_pause == "T", "SIGSTOP gagal membekukan proses"
assert state_after_resume != "T", "SIGCONT gagal melanjutkan proses"
print("PASS: mekanisme pause/resume berfungsi")

dummy.terminate()
