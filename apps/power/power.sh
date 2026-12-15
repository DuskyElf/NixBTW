#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
    echo "Usage: $0 <powersave|ultra-powersave|performance|screenpad>"
    exit 1
fi

MODE=$1

GPU_PCI_DEVICE=0000:01:00.0
GPU_PCI_PATH="/sys/bus/pci/devices/$GPU_PCI_DEVICE"

run_user_cmd() {
    # Bound every user-manager call. A hung systemctl must come back as a
    # failure (timeout exits 124) so voxtype_stop can refuse the switch and
    # voxtype_start can report it, instead of holding the lock forever.
    if [ -n "${SUDO_USER:-}" ]; then
        local user_uid
        user_uid=$(id -u "$SUDO_USER")
        timeout 30 sudo -u "$SUDO_USER" env XDG_RUNTIME_DIR="/run/user/$user_uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$user_uid/bus" "$@"
    else
        timeout 30 "$@"
    fi
}

# voxtype holds a Vulkan context on the dGPU while it runs, so it has to be
# gone before the PCI device is removed and restarted only after the modules
# are back. A stop that fails leaves the card powered; that is the safe side of
# the switch, so report it and do not continue.
voxtype_stop() {
    if ! run_user_cmd systemctl --user stop voxtype.service; then
        run_user_cmd notify-send "Power Mode" "voxtype did not stop; dGPU left on" --expire-time=2000 || true
        return 1
    fi
}

voxtype_start() {
    if ! run_user_cmd systemctl --user restart voxtype.service; then
        run_user_cmd notify-send "Power Mode" "voxtype did not start" --expire-time=2000 || true
    elif ! run_user_cmd systemctl --user is-active --quiet voxtype.service; then
        # The unit's ConditionPathExists makes a start without the card a
        # silent success, so check the result instead of trusting the exit.
        run_user_cmd notify-send "Power Mode" "voxtype did not start" --expire-time=2000 || true
    fi
}

# Stopping the unit is part of the switch, not best effort: a root shell has no
# user manager to stop, and then the dGPU removal would fail under a live
# Vulkan context while the script still reported success.
require_session_user() {
    if [ -z "${SUDO_USER:-}" ]; then
        echo "${0##*/}: run through sudo from the desktop session so voxtype can be stopped" >&2
        exit 1
    fi
}

# zen's RDD holds renderD129/nvidia0 behind a Vulkan context (invisible to
# nvidia-smi), so only known RDD holders are killed. Compositor processes
# keep their device access and are never signalled here.
kill_gpu_holders() {
    local pid
    local killed=0
    for pid in $(ls -l /proc/*/fd/* 2>/dev/null | grep -E "nvidia|renderD129" | sed -n 's|/proc/\([0-9]*\)/fd.*|\1|p' | sort -u); do
        if [ -r "/proc/$pid/comm" ] && grep -qx "RDD Process" "/proc/$pid/comm" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            killed=1
        fi
    done
    if [ "$killed" = 1 ]; then
        sleep 1
    fi
}

remove_gpu() {
    # A write to the remove file can block in the kernel, and bash cannot
    # time that write out. Only write it while the device is still present.
    # A device already gone needs no second removal attempt, and the unload
    # after this stays best effort because the modules may still be in use.
    if [ -e "$GPU_PCI_PATH" ]; then
        echo 1 > "$GPU_PCI_PATH/remove" || true
    fi
}

# One mode switch at a time. Each key press spawns a fresh sudo process, so
# repeated presses used to queue behind a remove write stuck in the kernel,
# one new process per press. flock on fd 9 stays held until this process
# exits. The try is non-blocking, so a later press reports and exits at once
# instead of queueing.
#
# Screenpad stays outside this lock. Its slider calls are short independent
# backlight writes, and holding one behind a mode switch would leave the
# panel showing a brightness the user already moved past.
case "$MODE" in
powersave | ultra-powersave | performance)
    exec 9>>/run/power.sh.lock
    if ! flock -n 9; then
        run_user_cmd notify-send "Power Mode" "A power mode switch is already running" --expire-time=2000 || true
        exit 0
    fi
    ;;
esac

if [ "$MODE" = "screenpad" ]; then
    STATE=${2:-}
    # Baked into the root-only copy by apps/power.nix from the host config, so
    # no argument can point the NOPASSWD rule at another backlight. The
    # writable ~/.config copy has no value here and always takes the error
    # branch; run the root copy instead.
    DEVICE=${SCREENPAD_DEVICE:-}
    if [ -z "$DEVICE" ]; then
        echo "SCREENPAD_DEVICE is unset; use the root copy at /usr/local/sbin/power.sh" >&2
        exit 1
    fi
    if [ "$STATE" != "off" ] && [ "$STATE" != "on" ]; then
        echo "Usage: $0 screenpad <on|off>"
        exit 1
    fi
    # bl_power follows the backlight class: 0 unblanks (the panel is lit),
    # 4 blanks it (dark). The asus-wmi driver inverts the ACPI argument
    # internally, which is why a raw 0 here is not "off". Verified on this
    # UX581GV with kernel 7.3.4.
    if [ "$STATE" = "off" ]; then
        echo 4 > "/sys/class/backlight/$DEVICE/bl_power"
    else
        echo 0 > "/sys/class/backlight/$DEVICE/bl_power"
    fi
elif [ "$MODE" = "ultra-powersave" ]; then
    # Switch to ultra-powersave mode (force-remove dGPU)
    require_session_user
    # A hang here aborts the switch before any sysfs write, because set -e
    # stops the script on the timeout exit. The card stays powered, which
    # is the safe side, and the freed lock lets the next press try again
    # instead of queueing behind this one.
    timeout 30 auto-cpufreq --force powersave
    voxtype_stop
    # Kill known holders before the first remove attempt, not only after a
    # failed one. A remove write against a held device is the write that
    # can stick in the kernel, and that write cannot be timed out.
    kill_gpu_holders
    remove_gpu
    timeout 30 modprobe -r nvidia_uvm nvidia_drm nvidia_modeset nvidia || true
    if lsmod | grep -q "^nvidia"; then
        kill_gpu_holders
        remove_gpu
        timeout 30 modprobe -r nvidia_uvm nvidia_drm nvidia_modeset nvidia || true
    fi
    run_user_cmd notify-send "Power Mode" "Switched to ultra-powersave mode" --expire-time=500
elif [ "$MODE" = "powersave" ]; then
    # Switch to powersave mode (reset CPU, force-remove dGPU like ultra)
    require_session_user
    # Same timeout rule as ultra-powersave. A failed reset aborts before
    # voxtype stops and before any sysfs write.
    timeout 30 auto-cpufreq --force reset
    voxtype_stop
    kill_gpu_holders
    remove_gpu
    timeout 30 modprobe -r nvidia_uvm nvidia_drm nvidia_modeset nvidia || true
    if lsmod | grep -q "^nvidia"; then
        kill_gpu_holders
        remove_gpu
        timeout 30 modprobe -r nvidia_uvm nvidia_drm nvidia_modeset nvidia || true
    fi
    run_user_cmd notify-send "Power Mode" "Switched to powersave mode" --expire-time=500
elif [ "$MODE" = "performance" ]; then
    # Switch to performance mode
    timeout 30 auto-cpufreq --force reset
    # Rescan only when the device is absent. Rescanning a present card adds
    # nothing, and a repeat press after a successful switch is a no-op here
    # instead of poking a live device.
    if [ ! -e "$GPU_PCI_PATH" ]; then
        echo 1 > /sys/bus/pci/rescan
    fi
    # Load only the modules that are not loaded yet. A module that is
    # already up needs no load call, and skipping it avoids waiting on the
    # module loader for a driver that is running fine. The timeout turns a
    # loader hang into a failed switch. A failed load aborts before
    # voxtype_start, so success is never reported against a half loaded
    # driver. nvidia_uvm backs /dev/nvidia-uvm for CUDA. Without it cuInit
    # fails (999) while nvidia-smi still works, and ollama silently falls
    # back to CPU inference.
    for module in nvidia nvidia_uvm nvidia_modeset nvidia_drm; do
        if ! lsmod | grep -q "^$module "; then
            timeout 60 modprobe "$module"
        fi
    done
    # Settling is best effort once the modules are loaded. voxtype_start
    # checks is-active itself, so a settle timeout reports through that
    # path instead of aborting with the driver ready.
    timeout 30 udevadm settle || true
    voxtype_start
    run_user_cmd notify-send "Power Mode" "Switched to performance mode" --expire-time=500
else
    echo "Error: Invalid mode '$MODE'"
    echo "Usage: $0 <powersave|ultra-powersave|performance>"
    exit 1
fi
