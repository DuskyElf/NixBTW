#!/usr/bin/env bash
# Power mode helper. Two entry shapes, one script:
#
#   power.sh <mode>           Starter. Validates the mode, then starts the
#                             power-mode@<mode>.service oneshot (apps/power.nix)
#                             and waits for it. This is the sudo NOPASSWD entry
#                             the keybinds call, so the long work runs under
#                             systemd with its TimeoutStartSec, not in the
#                             keybind-spawned shell.
#   power.sh --apply <mode>   The reconciler systemd runs as ExecStart. It
#                             reads the actual GPU state, acts only on the
#                             difference from the desired state, verifies by
#                             reading the state back, and fails degraded
#                             instead of reporting success on a mismatch.
#   power.sh screenpad <on|off>
#                             Short direct backlight write. The caller reads
#                             bl_power back itself, so this stays outside the
#                             service and outside the mode lockstep.
#
# No mode removes, rescans, or unloads the dGPU any more. The card stays
# bound. Powersave modes stop voxtype (after the holder preflight passes),
# set the CPU profile, and put the card on runtime power management auto.
# Performance reconciles the card to bound plus loaded modules plus runtime
# PM on, checks nvidia-smi, and only then starts voxtype.
#
# Every external command that can wait on a kernel or manager round trip
# runs under timeout. Every sysfs write is verified by polling the actual
# state every half second inside a bounded settle window, with bounded
# retries and backoff on a mismatch. A failed step exits nonzero, writes a
# degraded state file, notifies the failure, and does not leave voxtype
# half started.

set -uo pipefail

APPLY=0
if [ "${1:-}" = "--apply" ]; then
    APPLY=1
    shift
fi

MODE=${1:-}

# Baked into the root-only copy by apps/power.nix from the host config. The
# dash form keeps a baked empty value (a host with no dGPU) empty instead of
# falling back to this default.
GPU_PCI_PATH=${GPU_PCI_PATH-/sys/bus/pci/devices/0000:01:00.0}
GPU_PCI_ID=${GPU_PCI_PATH##*/}
PCI_DRIVERS_PATH=${GPU_PCI_PATH%/devices/*}/drivers
NVIDIA_BIND_PATH=$PCI_DRIVERS_PATH/nvidia/bind
RENDER_BY_PATH=/dev/dri/by-path
PROC_ROOT=/proc
STATE_FILE=${POWER_MODE_STATE_FILE:-/run/power-mode.state}

# Settle windows, in half-second polls.
SETTLE_POLLS=20
BIND_POLLS=6
HOLDER_POLLS=10
VOXTYPE_POLLS=20
VERIFY_ATTEMPTS=3

ACTUAL_PRESENT=0
ACTUAL_DRIVER=
ACTUAL_PM=
ACTUAL_SMI=unknown
MODULES_TEXT=
OTHER_HOLDERS=
RDD_HOLDERS=

log() {
    local msg=$1
    printf 'power.sh[%s]: %s\n' "${MODE:-none}" "$msg" >&2
    timeout 5 logger -t power-mode -- "$msg" >/dev/null 2>&1 || true
}

session_user() {
    # The systemd unit sets SESSION_USER. A manual sudo run has SUDO_USER.
    # Both name the desktop user whose manager runs voxtype and notify-send.
    printf '%s' "${SESSION_USER:-${SUDO_USER:-}}"
}

run_user_cmd() {
    # Bound every user-manager call. A hung systemctl returns as a failure
    # (timeout exits 124) so the caller can refuse or report the switch
    # instead of holding the service until TimeoutStartSec kills it.
    local secs=$1
    shift
    local user
    user=$(session_user)
    if [ -z "$user" ]; then
        log "no session user for: $*"
        return 1
    fi
    local user_uid
    user_uid=$(timeout 5 id -u "$user" 2>/dev/null) || return 1
    timeout "$secs" sudo -u "$user" env \
        XDG_RUNTIME_DIR="/run/user/$user_uid" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$user_uid/bus" \
        "$@"
}

notify_mode() {
    local msg=$1
    run_user_cmd 10 notify-send "Power Mode" "$msg" --expire-time=2000 >/dev/null 2>&1 || true
}

read_trim() {
    # Bash builtin read of a small sysfs file. No external cat to bound.
    local path=$1
    local value=
    if [ -r "$path" ]; then
        value=$(<"$path")
    fi
    printf '%s' "$value"
}

refresh_modules() {
    MODULES_TEXT=$(timeout 5 lsmod 2>/dev/null) || MODULES_TEXT=
}

module_loaded() {
    printf '%s\n' "$MODULES_TEXT" | grep -q "^$1 "
}

smi_bin() {
    # PATH first (tests stub it there). The store wrapper pins PATH to the
    # runtime inputs, which hold no nvidia-smi, so production falls back to
    # the running system's driver userspace, version matched to the kernel
    # module by construction.
    if command -v nvidia-smi >/dev/null 2>&1; then
        command -v nvidia-smi
        return 0
    fi
    if [ -x /run/current-system/sw/bin/nvidia-smi ]; then
        printf '%s' /run/current-system/sw/bin/nvidia-smi
        return 0
    fi
    return 1
}

refresh_smi() {
    local bin
    if ! bin=$(smi_bin); then
        ACTUAL_SMI=missing
        return 1
    fi
    local out
    out=$(timeout 10 "$bin" -L 2>/dev/null) || out=
    if [ -n "$out" ]; then
        ACTUAL_SMI=ok
        return 0
    fi
    ACTUAL_SMI=fail
    return 1
}

read_actual() {
    ACTUAL_PRESENT=0
    ACTUAL_DRIVER=
    ACTUAL_PM=
    if [ -e "$GPU_PCI_PATH" ]; then
        ACTUAL_PRESENT=1
    fi
    if [ -L "$GPU_PCI_PATH/driver" ]; then
        local target
        target=$(readlink "$GPU_PCI_PATH/driver" 2>/dev/null || true)
        target=${target%/}
        ACTUAL_DRIVER=${target##*/}
    fi
    ACTUAL_PM=$(read_trim "$GPU_PCI_PATH/power/control")
    refresh_modules
    refresh_smi || true
    log "actual state: present=$ACTUAL_PRESENT driver=${ACTUAL_DRIVER:-none} runtime_pm=${ACTUAL_PM:-none} nvidia-smi=$ACTUAL_SMI"
}

write_state() {
    local result=$1
    local ts
    ts=$(timeout 5 date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || ts=$EPOCHSECONDS
    {
        printf 'mode=%s\n' "$MODE"
        printf 'result=%s\n' "$result"
        printf 'present=%s\n' "$ACTUAL_PRESENT"
        printf 'driver=%s\n' "${ACTUAL_DRIVER:-none}"
        printf 'runtime_pm=%s\n' "${ACTUAL_PM:-none}"
        printf 'nvidia_smi=%s\n' "$ACTUAL_SMI"
        printf 'timestamp=%s\n' "$ts"
    } >"$STATE_FILE" 2>/dev/null || log "could not write state file $STATE_FILE"
}

voxtype_is_active() {
    run_user_cmd 10 systemctl --user is-active --quiet voxtype.service >/dev/null 2>&1
}

voxtype_stop() {
    log "step start: stop voxtype"
    if ! run_user_cmd 30 systemctl --user stop voxtype.service >/dev/null 2>&1; then
        log "step fail: stop voxtype (systemctl stop failed or timed out)"
        return 1
    fi
    local i=0
    while [ "$i" -lt "$VOXTYPE_POLLS" ]; do
        if ! voxtype_is_active; then
            log "step finish: stop voxtype (inactive on poll $i)"
            return 0
        fi
        sleep 0.5
        i=$((i + 1))
    done
    log "step fail: voxtype still active after stop"
    return 1
}

voxtype_ensure_off() {
    # Failure cleanup. Best effort: the switch has already failed, and this
    # only has to not leave a half started daemon behind.
    run_user_cmd 30 systemctl --user stop voxtype.service >/dev/null 2>&1 || true
}

voxtype_start() {
    log "step start: start voxtype"
    if ! run_user_cmd 30 systemctl --user restart voxtype.service >/dev/null 2>&1; then
        log "step fail: start voxtype (systemctl restart failed or timed out)"
        return 1
    fi
    # The unit's ConditionPathExists makes a start without the card a silent
    # success, so poll the result instead of trusting the restart exit.
    local i=0
    while [ "$i" -lt "$VOXTYPE_POLLS" ]; do
        if voxtype_is_active; then
            log "step finish: start voxtype (active on poll $i)"
            return 0
        fi
        sleep 0.5
        i=$((i + 1))
    done
    log "step fail: voxtype not active within the settle window"
    return 1
}

render_node() {
    # The NVIDIA render node, resolved through the PCI by-path link. The
    # renderD number is created by the kernel and moves when devices come
    # and go, so no number is ever hardcoded here.
    local link="$RENDER_BY_PATH/pci-$GPU_PCI_ID-render"
    if [ -L "$link" ]; then
        local target
        target=$(readlink "$link" 2>/dev/null || true)
        printf '%s' "${target##*/}"
        return 0
    fi
    return 1
}

scan_holders() {
    OTHER_HOLDERS=
    RDD_HOLDERS=
    local node
    node=$(render_node) || node=
    local fd target pid comm seen=' '
    for fd in "$PROC_ROOT"/*/fd/*; do
        [ -L "$fd" ] || continue
        target=$(readlink "$fd" 2>/dev/null || true)
        case "$target" in
        "/dev/dri/$node" | /dev/nvidia*)
            ;;
        *)
            continue
            ;;
        esac
        pid=${fd#"$PROC_ROOT"/}
        pid=${pid%%/*}
        case "$seen" in
        *" $pid "*)
            continue
            ;;
        esac
        seen="$seen$pid "
        # A dead pid holds no fds. Its /proc entry is gone or a zombie, and
        # the fd links under a zombie read empty, so this never fires live.
        pid_alive "$pid" || continue
        comm=$(read_trim "$PROC_ROOT/$pid/comm")
        if [ "$comm" = "RDD Process" ]; then
            RDD_HOLDERS="$RDD_HOLDERS $pid"
        else
            OTHER_HOLDERS="$OTHER_HOLDERS $pid:$comm"
        fi
    done
}

pid_alive() {
    kill -0 "$1" 2>/dev/null || return 1
    # A zombie closed its fds at exit but still answers kill -0 until its
    # parent reaps it. The stat state field says dead when it reads Z.
    local stat_path="$PROC_ROOT/$1/stat"
    if [ -r "$stat_path" ]; then
        local stat rest
        stat=$(read_trim "$stat_path")
        rest=${stat##*) }
        [ "${rest%% *}" = "Z" ] && return 1
    fi
    return 0
}

kill_rdd_holders() {
    local pid
    for pid in $RDD_HOLDERS; do
        log "step: kill known GPU holder pid $pid (RDD Process)"
        kill "$pid" 2>/dev/null || true
    done
    # Poll process exit for up to 5 seconds instead of one blind sleep.
    local i=0
    while [ "$i" -lt "$HOLDER_POLLS" ]; do
        local any_alive=0
        for pid in $RDD_HOLDERS; do
            if pid_alive "$pid" && [ -e "$PROC_ROOT/$pid/comm" ]; then
                any_alive=1
            fi
        done
        [ "$any_alive" = 0 ] && return 0
        sleep 0.5
        i=$((i + 1))
    done
    log "step fail: RDD holder still alive after 5 seconds"
    return 1
}

preflight_holders() {
    log "step start: GPU holder preflight"
    scan_holders
    if [ -n "$OTHER_HOLDERS" ]; then
        # Refuse unchanged: no CPU change, no power change, voxtype keeps
        # running, and no process outside the known list is ever signalled.
        log "step fail: holder preflight refused, other holders:$OTHER_HOLDERS"
        return 1
    fi
    if [ -n "$RDD_HOLDERS" ]; then
        if ! kill_rdd_holders; then
            return 1
        fi
        scan_holders
        if [ -n "$OTHER_HOLDERS$RDD_HOLDERS" ]; then
            log "step fail: holder preflight refused after RDD kill, remaining:$OTHER_HOLDERS$RDD_HOLDERS"
            return 1
        fi
    fi
    log "step finish: GPU holder preflight (no holders remain)"
    return 0
}

write_sysfs() {
    local path=$1
    local value=$2
    timeout 5 tee "$path" >/dev/null <<<"$value"
}

poll_file_value() {
    # Poll every half second up to ENTRIES polls. Returns 0 on the first
    # readback equal to the wanted value.
    local path=$1
    local want=$2
    local polls=$3
    local i=0
    while [ "$i" -le "$polls" ]; do
        if [ "$(read_trim "$path")" = "$want" ]; then
            return 0
        fi
        [ "$i" = "$polls" ] && break
        sleep 0.5
        i=$((i + 1))
    done
    return 1
}

retry_write_verify() {
    # Write, verify by poll, retry up to 3 attempts with 1s then 2s backoff.
    local path=$1
    local value=$2
    local polls=$3
    local attempt=1
    while [ "$attempt" -le "$VERIFY_ATTEMPTS" ]; do
        log "step: write $value to $path (attempt $attempt of $VERIFY_ATTEMPTS)"
        if write_sysfs "$path" "$value"; then
            if poll_file_value "$path" "$value" "$polls"; then
                log "step finish: $path reads back $value"
                return 0
            fi
            log "step: $path did not read back $value within the settle window"
        else
            log "step: write to $path failed or timed out"
        fi
        if [ "$attempt" = 1 ]; then
            sleep 1
        elif [ "$attempt" = 2 ]; then
            sleep 2
        fi
        attempt=$((attempt + 1))
    done
    return 1
}

driver_is_nvidia() {
    [ -L "$GPU_PCI_PATH/driver" ] || return 1
    local target
    target=$(readlink "$GPU_PCI_PATH/driver" 2>/dev/null || true)
    target=${target%/}
    [ "${target##*/}" = "nvidia" ]
}

poll_driver_nvidia() {
    local polls=$1
    local i=0
    while [ "$i" -le "$polls" ]; do
        driver_is_nvidia && return 0
        [ "$i" = "$polls" ] && break
        sleep 0.5
        i=$((i + 1))
    done
    return 1
}

ensure_bound() {
    if driver_is_nvidia; then
        log "step finish: GPU already bound to nvidia"
        return 0
    fi
    log "step start: GPU present but not bound to nvidia, reconciling"
    # Load nvidia only. Nothing in this script ever unloads a module.
    refresh_modules
    if ! module_loaded nvidia; then
        log "step: load module nvidia"
        if ! timeout 30 modprobe nvidia >/dev/null 2>&1; then
            log "step fail: modprobe nvidia failed or timed out"
            return 1
        fi
        if poll_driver_nvidia "$SETTLE_POLLS"; then
            log "step finish: modprobe bound the GPU to nvidia"
            return 0
        fi
        log "step: nvidia loaded but GPU still unbound, trying explicit bind"
    fi
    if [ ! -e "$NVIDIA_BIND_PATH" ]; then
        log "step fail: $NVIDIA_BIND_PATH does not exist, cannot bind"
        return 1
    fi
    local attempt=1
    while [ "$attempt" -le "$VERIFY_ATTEMPTS" ]; do
        log "step: bind $GPU_PCI_ID via $NVIDIA_BIND_PATH (attempt $attempt of $VERIFY_ATTEMPTS)"
        if write_sysfs "$NVIDIA_BIND_PATH" "$GPU_PCI_ID"; then
            if poll_driver_nvidia "$BIND_POLLS"; then
                log "step finish: GPU bound to nvidia"
                return 0
            fi
            log "step: driver did not become nvidia within the settle window"
        else
            log "step: bind write failed or timed out"
        fi
        if [ "$attempt" = 1 ]; then
            sleep 1
        elif [ "$attempt" = 2 ]; then
            sleep 2
        fi
        attempt=$((attempt + 1))
    done
    return 1
}

ensure_modules() {
    local module
    for module in nvidia nvidia_uvm nvidia_modeset nvidia_drm; do
        refresh_modules
        if module_loaded "$module"; then
            continue
        fi
        log "step: load module $module"
        if ! timeout 30 modprobe "$module" >/dev/null 2>&1; then
            log "step fail: modprobe $module failed or timed out"
            return 1
        fi
        refresh_modules
        if ! module_loaded "$module"; then
            log "step fail: module $module still not loaded after modprobe"
            return 1
        fi
    done
    # nvidia_uvm backs /dev/nvidia-uvm for CUDA. Without it cuInit fails
    # while nvidia-smi still works, and ollama falls back to CPU inference.
    log "step finish: all nvidia modules loaded"
    return 0
}

set_runtime_pm() {
    local want=$1
    local path="$GPU_PCI_PATH/power/control"
    if [ "$(read_trim "$path")" = "$want" ]; then
        log "step finish: runtime PM already $want"
        return 0
    fi
    if retry_write_verify "$path" "$want" "$SETTLE_POLLS"; then
        ACTUAL_PM=$want
        return 0
    fi
    ACTUAL_PM=$(read_trim "$path")
    log "step fail: runtime PM did not settle to $want (reads ${ACTUAL_PM:-none})"
    return 1
}

cpu_profile() {
    local mode=$1
    local action=reset
    if [ "$mode" = "ultra-powersave" ]; then
        action=powersave
    fi
    log "step start: auto-cpufreq --force $action"
    if ! timeout 30 auto-cpufreq --force "$action" >/dev/null 2>&1; then
        log "step fail: auto-cpufreq --force $action failed or timed out"
        return 1
    fi
    log "step finish: auto-cpufreq --force $action"
    return 0
}

finish_failed() {
    # $1 is the reason. $2 is 1 when voxtype was started or stopped by this
    # run and must be left off, 0 when the run refused before touching it.
    local reason=$1
    local cleanup=${2:-0}
    if [ "$cleanup" = 1 ]; then
        voxtype_ensure_off
    fi
    read_actual
    write_state degraded
    log "fail: $reason"
    notify_mode "Switch to $MODE failed: $reason"
    exit 1
}

finish_success() {
    read_actual
    write_state success
    log "finish: switched to $MODE"
    notify_mode "Switched to $MODE mode"
    exit 0
}

apply_powersave() {
    local mode=$1
    read_actual
    if [ -z "$(session_user)" ]; then
        finish_failed "no session user to stop voxtype through" 0
    fi
    if [ "$ACTUAL_PRESENT" != 1 ]; then
        finish_failed "GPU $GPU_PCI_ID is not present in sysfs" 0
    fi
    if ! preflight_holders; then
        finish_failed "GPU holder preflight refused the switch" 0
    fi
    if ! voxtype_stop; then
        finish_failed "voxtype did not stop" 1
    fi
    if ! cpu_profile "$mode"; then
        finish_failed "auto-cpufreq failed" 1
    fi
    if ! set_runtime_pm auto; then
        finish_failed "runtime PM did not settle to auto" 1
    fi
    finish_success
}

apply_performance() {
    read_actual
    if [ -z "$(session_user)" ]; then
        finish_failed "no session user to start voxtype through" 0
    fi
    if [ "$ACTUAL_PRESENT" != 1 ]; then
        finish_failed "GPU $GPU_PCI_ID is not present in sysfs" 0
    fi
    if ! ensure_bound; then
        finish_failed "GPU is present but not bound to nvidia" 0
    fi
    if ! ensure_modules; then
        finish_failed "nvidia modules are not all loaded" 0
    fi
    if ! set_runtime_pm on; then
        finish_failed "runtime PM did not settle to on" 0
    fi
    # Bound check and nvidia-smi must pass in this same run before voxtype
    # starts. A start into an unbound card is the CPU fallback storm.
    read_actual
    if ! driver_is_nvidia; then
        finish_failed "GPU driver is not nvidia after reconciliation" 0
    fi
    if ! refresh_smi; then
        finish_failed "nvidia-smi does not see a device" 0
    fi
    if ! cpu_profile performance; then
        finish_failed "auto-cpufreq reset failed" 0
    fi
    if ! voxtype_start; then
        finish_failed "voxtype did not start" 1
    fi
    finish_success
}

apply_mode() {
    case "$MODE" in
    powersave | ultra-powersave)
        apply_powersave "$MODE"
        ;;
    performance)
        apply_performance
        ;;
    *)
        log "fail: invalid mode passed to --apply: $MODE"
        exit 1
        ;;
    esac
}

start_mode() {
    case "$MODE" in
    powersave | ultra-powersave | performance)
        ;;
    *)
        echo "Usage: $0 <powersave|ultra-powersave|performance|screenpad on|off>" >&2
        exit 1
        ;;
    esac
    local unit="power-mode@$MODE.service"
    log "step start: start $unit through systemctl"
    # The unit carries TimeoutStartSec. This bound only stops the starter
    # from waiting past the unit's own timeout.
    if timeout 100 systemctl start "$unit" >/dev/null 2>&1; then
        log "step finish: $unit succeeded"
        exit 0
    fi
    local rc=$?
    log "step fail: $unit failed or timed out (rc=$rc)"
    notify_mode "Switch to $MODE failed; see journalctl -u $unit"
    exit 1
}

screenpad_mode() {
    local state=${1:-}
    # Baked into the root-only copy by apps/power.nix from the host config, so
    # no argument can point the NOPASSWD rule at another backlight. The
    # writable checkout copy has no value here and always takes the error
    # branch; run the root copy instead.
    local device=${SCREENPAD_DEVICE:-}
    if [ -z "$device" ]; then
        echo "SCREENPAD_DEVICE is unset; use the root copy at /usr/local/sbin/power.sh" >&2
        exit 1
    fi
    local value
    case "$state" in
    off)
        value=4
        ;;
    on)
        value=0
        ;;
    *)
        echo "Usage: $0 screenpad <on|off>" >&2
        exit 1
        ;;
    esac
    # bl_power follows the backlight class: 0 unblanks (the panel is lit),
    # 4 blanks it (dark). Verified by polling the readback, not one write.
    if retry_write_verify "/sys/class/backlight/$device/bl_power" "$value" "$SETTLE_POLLS"; then
        exit 0
    fi
    echo "power.sh: screenpad $state did not settle bl_power to $value" >&2
    exit 1
}

if [ "$APPLY" = 1 ]; then
    if [ -z "$MODE" ] || [ "$MODE" = "screenpad" ]; then
        echo "Usage: $0 --apply <powersave|ultra-powersave|performance>" >&2
        exit 1
    fi
    apply_mode
elif [ "$MODE" = "screenpad" ]; then
    screenpad_mode "${2:-}"
else
    start_mode
fi
