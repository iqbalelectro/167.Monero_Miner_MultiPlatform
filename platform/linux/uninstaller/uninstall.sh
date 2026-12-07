#!/bin/bash
# uninstall.sh - complete removal of every Linux artifact this toolkit installs
# Run: sudo bash uninstall.sh
set -u

echo "=== Miner Toolkit Uninstaller (Linux) ==="

if [ "$(id -u)" -ne 0 ]; then
    echo "needs root: sudo bash $0"
    exit 1
fi

# ---------- 1. stop supervisor process ----------
echo ""
echo "[1/6] Stopping supervisor and miner processes..."
pkill -f "activity_aware_miner.py" 2>/dev/null && echo "  stopped: activity_aware_miner.py"
pkill -f "systemd-helper" 2>/dev/null && echo "  stopped: systemd-helper"
pkill -f "xmrig" 2>/dev/null && echo "  stopped: xmrig"
pkill -f "\.cache-helper" 2>/dev/null && echo "  stopped: .cache-helper"

# ---------- 2. unload kernel modules ----------
echo ""
echo "[2/6] Unloading kernel modules..."
for module_name in at24 helper_rootkit; do
    if lsmod | grep -q "^${module_name} "; then
        # try rmmod first; fall back to modprobe -r for dependency handling
        if rmmod "$module_name" 2>/dev/null; then
            echo "  unloaded: $module_name"
        elif modprobe -r "$module_name" 2>/dev/null; then
            echo "  unloaded (modprobe): $module_name"
        else
            echo "  FAILED to unload: $module_name (in use?)"
        fi
    fi
done

# remove any copies dropped into the module tree
for module_path in $(find /lib/modules -name "at24.ko" -o -name "helper_rootkit.ko" 2>/dev/null); do
    # only remove ours, never the distro one (distro ships .ko.zst, not .ko)
    rm -f "$module_path" && echo "  deleted module file: $module_path"
done
depmod -a 2>/dev/null && echo "  dependency cache rebuilt"

# ---------- 3. remove autoload persistence ----------
echo ""
echo "[3/6] Removing autoload configuration..."
for config_file in /etc/modules-load.d/at24.conf /etc/modules-load.d/helper_rootkit.conf /etc/modules-load.d/syshelper.conf; do
    if [ -f "$config_file" ]; then
        rm -f "$config_file" && echo "  deleted: $config_file"
    fi
done

# ---------- 4. remove miner binaries and hidden directories ----------
echo ""
echo "[4/6] Deleting miner files and hidden directories..."
for target_user_home in /home/* /root; do
    for candidate_directory in \
        "$target_user_home/.cache/.syshelper" \
        "$target_user_home/.local/share/.cache-helper" \
        "$target_user_home/.cache-helper"; do
        if [ -d "$candidate_directory" ]; then
            rm -rf "$candidate_directory" && echo "  deleted: $candidate_directory"
        fi
    done
done

# ---------- 5. remove shell persistence ----------
echo ""
echo "[5/6] Cleaning shell rc persistence..."
for target_user_home in /home/* /root; do
    for rc_file in "$target_user_home/.bashrc" "$target_user_home/.profile" "$target_user_home/.zshrc"; do
        if [ -f "$rc_file" ] && grep -qE "setsid|cache-helper|syshelper" "$rc_file"; then
            # keep a backup before touching the file
            cp "$rc_file" "${rc_file}.bak-uninstall-$(date +%s)"
            grep -vE "setsid.*(cache-helper|syshelper|xmrig)|cache-helper|syshelper" "$rc_file" > "${rc_file}.tmp.$$"
            mv "${rc_file}.tmp.$$" "$rc_file"
            chown --reference="${rc_file}.bak-uninstall-"* "$rc_file" 2>/dev/null
            echo "  cleaned: $rc_file"
        fi
    done
done

# remove any systemd user service left behind
for target_user_home in /home/* /root; do
    for service_file in "$target_user_home/.config/systemd/user/systemd-helper.service" \
                        "$target_user_home/.config/systemd/user/at24.service"; do
        if [ -f "$service_file" ]; then
            rm -f "$service_file" && echo "  deleted: $service_file"
        fi
    done
done

# ---------- 6. verify ----------
echo ""
echo "[6/6] Verification..."
remaining_issues=0

for module_name in at24 helper_rootkit; do
    if lsmod | grep -q "^${module_name} "; then
        echo "  REMAINING: module still loaded: $module_name"
        remaining_issues=$((remaining_issues + 1))
    fi
done

for process_pattern in "activity_aware_miner" "syshelper" "xmrig"; do
    if pgrep -f "$process_pattern" > /dev/null 2>&1; then
        echo "  REMAINING: process still running: $process_pattern"
        remaining_issues=$((remaining_issues + 1))
    fi
done

for target_user_home in /home/* /root; do
    for candidate_directory in "$target_user_home/.cache/.syshelper" "$target_user_home/.local/share/.cache-helper"; do
        if [ -d "$candidate_directory" ]; then
            echo "  REMAINING: directory still present: $candidate_directory"
            remaining_issues=$((remaining_issues + 1))
        fi
    done
done

echo ""
if [ "$remaining_issues" -eq 0 ]; then
    echo "  CLEAN - nothing left behind"
else
    echo "  $remaining_issues issue(s) remaining (see above)"
fi

echo ""
echo "=== Uninstall finished ==="
