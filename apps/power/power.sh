#!/usr/bin/env bash
# Power mode helper. Two entry shapes, one script:
#
#   power.sh <mode>           Starter. Validates the mode, writes the status
#                             file as "starting" before asking systemd, then
#                             starts power-mode@<mode>.service with --no-block
#                             so the keybind returns at once. This is the sudo
#                             NOPASSWD entry the keybinds call, so the long
#                             work runs under systemd with its TimeoutStartSec.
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
# No mode removes, rescans, or unloads the dGPU. Powersave modes set the CPU
# profile and unbind the card from the nvidia driver (writing the PCI id to
# /sys/bus/pci/drivers/nvidia/unbind), verifying the driver link is gone and
# nvidia-smi sees no device. Performance reconciles through ensure_bound:
# rebind if needed, load modules, set runtime PM on, and check nvidia-smi. No
# mode touches voxtype.
#
# The status file is the only feedback path to the desktop. It is replaced
# atomically (temp file + mv) as root owned by 0644, carrying mode, state
# (starting/working/success/failed), step label, detail, and timestamp; the
# Quickshell power-mode pill watches it. No desktop notification command runs
# here.
#
# Every external command that can wait on a kernel or manager round trip
# runs under timeout. Every sysfs write is verified by polling the actual
# state every half second inside a bounded settle window. A failed step exits
# nonzero and writes a failed state file.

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
NVIDIA_UNBIND_PATH=$PCI_DRIVERS_PATH/nvidia/unbind
RENDER_BY_PATH=/dev/dri/by-path
PROC_ROOT=/proc
STATE_FILE=${POWER_MODE_STATE_FILE:-/run/power-mode.state}

# Settle windows, in half-second polls.
SETTLE_POLLS=20
BIND_POLLS=6
HOLDER_POLLS=10
VERIFY_ATTEMPTS=3

ACTUAL_PRESENT=0
ACTUAL_DRIVER=
ACTUAL_PM=
ACTUAL_SMI=unknown
MODULES_TEXT=
OTHER_HOLDERS=
RDD_HOLDERS=
HOLDER_DETAIL=
UNBIND_ERROR=
STATE_FINAL=0

log() {
    local msg=$1
    printf 'power.sh[%s]: %s\n' "${MODE:-none}" "$msg" >&2
    timeout 5 logger -t power-mode -- "$msg" >/dev/null 2>&1 || true
    # The apply path refreshes the status file on every step line, until the
    # final success/failed write sets STATE_FINAL. The starter writes its own
    # starting record before the unit exists.
    if [ "$APPLY" = 1 ] && [ "$STATE_FINAL" = 0 ]; then
        case "$msg" in
        "step start: "* | "step finish: "* | "step fail: "* | "step: "*)
            write_state working "$msg" "$HOLDER_DETAIL"
            ;;
        esac
    fi
}

write_state() {
    # One root-written, user-readable file; temp+mv keeps a reader from
    # seeing a half-written record. Newlines are folded so a value can never
    # inject another field.
    local st=$1
    local step=$2
    local detail=$3
    step=${step//$'\n'/ }
    detail=${detail//$'\n'/ }
    local ts
    ts=$(timeout 5 date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || ts=${EPOCHSECONDS:-0}
    local tmp="${STATE_FILE}.tmp.$$"
    {
        printf 'mode=%s\n' "${MODE:-none}"
        printf 'state=%s\n' "$st"
        printf 'step=%s\n' "$step"
        printf 'detail=%s\n' "$detail"
        printf 'present=%s\n' "${ACTUAL_PRESENT:-0}"
        printf 'driver=%s\n' "${ACTUAL_DRIVER:-none}"
        printf 'runtime_pm=%s\n' "${ACTUAL_PM:-none}"
        printf 'nvidia_smi=%s\n' "${ACTUAL_SMI:-unknown}"
        printf 'timestamp=%s\n' "$ts"
    } >"$tmp" 2>/dev/null || {
        rm -f "$tmp" 2>/dev/null || true
        printf 'power.sh[%s]: could not write state file %s\n' "${MODE:-none}" "$STATE_FILE" >&2
        return 1
    }
    chmod 0644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$STATE_FILE" 2>/dev/null || {
        rm -f "$tmp" 2>/dev/null || true
        printf 'power.sh[%s]: could not replace state file %s\n' "${MODE:-none}" "$STATE_FILE" >&2
        return 1
    }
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
    # A live driver prints one "GPU <n>: ..." line per card. "No devices were
    # found" on stdout is not a device, so match the line shape.
    if [ -n "$out" ] && printf '%s\n' "$out" | grep -q '^GPU '; then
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
    # One find process over every pid's fd directory. The old loop forked
    # readlink once per open fd (~3300 fds on a desktop), which spent 6-12
    # seconds in kernel-time on a keypress; find matches the symlink targets
    # itself with no per-fd process.
    local out
    if [ -n "$node" ]; then
        out=$(timeout 5 find "$PROC_ROOT"/[0-9]*/fd -mindepth 1 -maxdepth 1 -type l \
            \( -lname '/dev/nvidia*' -o -lname "/dev/dri/$node" \) \
            -printf '%p\n' 2>/dev/null || true)
    else
        out=$(timeout 5 find "$PROC_ROOT"/[0-9]*/fd -mindepth 1 -maxdepth 1 -type l \
            -lname '/dev/nvidia*' -printf '%p\n' 2>/dev/null || true)
    fi
    local fd pid comm seen=' '
    while IFS= read -r fd; do
        [ -n "$fd" ] || continue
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
        [ -n "$comm" ] || comm=unknown
        if [ "$comm" = "RDD Process" ]; then
            RDD_HOLDERS="$RDD_HOLDERS $pid:$comm"
        else
            OTHER_HOLDERS="$OTHER_HOLDERS $pid:$comm"
        fi
    done <<<"$out"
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
    local entry pid
    for entry in $RDD_HOLDERS; do
        pid=${entry%%:*}
        log "step: kill known GPU holder pid $pid (RDD Process)"
        kill "$pid" 2>/dev/null || true
    done
    # Poll process exit for up to 5 seconds instead of one blind sleep.
    local i=0
    while [ "$i" -lt "$HOLDER_POLLS" ]; do
        local any_alive=0
        for entry in $RDD_HOLDERS; do
            pid=${entry%%:*}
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
    HOLDER_DETAIL=
    log "step start: GPU holder preflight"
    scan_holders
    if [ -n "$OTHER_HOLDERS" ]; then
        # Refuse unchanged: no CPU change, no power change, voxtype keeps
        # running, and no process outside the known list is ever signalled.
        HOLDER_DETAIL="other holders:$OTHER_HOLDERS"
        log "step fail: holder preflight refused, other holders:$OTHER_HOLDERS"
        return 1
    fi
    if [ -n "$RDD_HOLDERS" ]; then
        local rdd_detail=$RDD_HOLDERS
        if ! kill_rdd_holders; then
            HOLDER_DETAIL="RDD holders:$rdd_detail"
            return 1
        fi
        scan_holders
        if [ -n "$OTHER_HOLDERS$RDD_HOLDERS" ]; then
            HOLDER_DETAIL="remaining holders:$OTHER_HOLDERS$RDD_HOLDERS"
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

poll_driver_unbound() {
    local polls=$1
    local i=0
    while [ "$i" -le "$polls" ]; do
        driver_is_nvidia || return 0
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

unbind_gpu() {
    UNBIND_ERROR=
    # Bounded in three places: the sysfs write has its timeout, the driver
    # link poll has BIND_POLLS half-second sleeps, and nvidia-smi has its own
    # timeout inside refresh_smi. Any refusal or mismatch reports why and
    # leaves the failure to finish_failed, never a success claim.
    log "step start: GPU unbind from nvidia"
    if ! driver_is_nvidia; then
        log "step: GPU already unbound from nvidia"
    else
        if [ ! -e "$NVIDIA_UNBIND_PATH" ]; then
            UNBIND_ERROR="$NVIDIA_UNBIND_PATH does not exist"
            log "step fail: $UNBIND_ERROR"
            return 1
        fi
        log "step: write $GPU_PCI_ID to $NVIDIA_UNBIND_PATH"
        if ! write_sysfs "$NVIDIA_UNBIND_PATH" "$GPU_PCI_ID"; then
            UNBIND_ERROR="unbind write to $NVIDIA_UNBIND_PATH refused or timed out"
            log "step fail: $UNBIND_ERROR"
            return 1
        fi
        if ! poll_driver_unbound "$BIND_POLLS"; then
            UNBIND_ERROR="driver link stayed on nvidia after the unbind write"
            log "step fail: $UNBIND_ERROR"
            return 1
        fi
    fi
    if refresh_smi; then
        UNBIND_ERROR="nvidia-smi still sees a device after unbind"
        log "step fail: $UNBIND_ERROR"
        return 1
    fi
    log "step finish: GPU unbound from nvidia and nvidia-smi sees no device"
    return 0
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
    local reason=$1
    STATE_FINAL=1
    read_actual
    write_state failed "switch failed" "$reason"
    log "fail: $reason"
    exit 1
}

finish_success() {
    STATE_FINAL=1
    read_actual
    write_state success "switched to $MODE" "mode=$MODE"
    log "finish: switched to $MODE"
    exit 0
}

apply_powersave() {
    local mode=$1
    read_actual
    if [ "$ACTUAL_PRESENT" != 1 ]; then
        finish_failed "GPU $GPU_PCI_ID is not present in sysfs"
    fi
    if ! preflight_holders; then
        finish_failed "GPU holder preflight refused (${HOLDER_DETAIL# })"
    fi
    if ! cpu_profile "$mode"; then
        finish_failed "auto-cpufreq failed"
    fi
    if ! unbind_gpu; then
        finish_failed "GPU unbind failed: ${UNBIND_ERROR:-unknown reason}"
    fi
    finish_success
}

apply_performance() {
    read_actual
    if [ "$ACTUAL_PRESENT" != 1 ]; then
        finish_failed "GPU $GPU_PCI_ID is not present in sysfs"
    fi
    if ! ensure_bound; then
        finish_failed "GPU is present but not bound to nvidia"
    fi
    if ! ensure_modules; then
        finish_failed "nvidia modules are not all loaded"
    fi
    if ! set_runtime_pm on; then
        finish_failed "runtime PM did not settle to on"
    fi
    # Bound check and nvidia-smi must pass in this same run as dGPU
    # readiness checks before the switch reports success.
    read_actual
    if ! driver_is_nvidia; then
        finish_failed "GPU driver is not nvidia after reconciliation"
    fi
    if ! refresh_smi; then
        finish_failed "nvidia-smi does not see a device"
    fi
    if ! cpu_profile performance; then
        finish_failed "auto-cpufreq reset failed"
    fi
    finish_success
}

apply_mode() {
    case "$MODE" in
    powersave | ultra-powersave)
        log "step start: applying mode $MODE"
        apply_powersave "$MODE"
        ;;
    performance)
        log "step start: applying mode performance"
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
    # The status record lands before the unit can start, so the pill shows the
    # mode immediately and a watcher never sees a switch without it.
    write_state starting "queued $unit" "waiting for systemd"
    log "step start: start $unit through systemctl --no-block"
    timeout 10 systemctl start --no-block "$unit" >/dev/null 2>&1
    local rc=$?
    if [ "$rc" = 0 ]; then
        log "step finish: $unit queued"
        exit 0
    fi
    log "step fail: $unit could not be queued (rc=$rc)"
    write_state failed "could not queue $unit" "systemctl start --no-block exited $rc"
    exit 1
}

screenpad_mode() {
    local state=${1:-}
    # Baked into the root-only copy by apps/power.nix from the screenpad
    # contract, so no argument can point the NOPASSWD rule at another
    # backlight and no number is spelled here. The writable checkout copy has
    # no values and always takes the error branch; run the root copy instead.
    local device=${SCREENPAD_DEVICE:-}
    local bl_power=${SCREENPAD_BL_POWER:-}
    if [ -z "$device" ] || [ -z "$bl_power" ]; then
        echo "screenpad device or backlight path is unset; use the root copy at /usr/local/sbin/power.sh" >&2
        exit 1
    fi
    local value
    case "$state" in
    off)
        value=${SCREENPAD_BLANKED:-}
        ;;
    on)
        value=${SCREENPAD_LIT:-}
        ;;
    *)
        echo "Usage: $0 screenpad <on|off>" >&2
        exit 1
        ;;
    esac
    if [ -z "$value" ]; then
        echo "no baked value for $state; use the root copy at /usr/local/sbin/power.sh" >&2
        exit 1
    fi
    # The path encoding is the contract's: 0 unblanks (the panel is lit), 4
    # blanks it (dark). Verified by polling the readback, not one write.
    if retry_write_verify "$bl_power" "$value" "$SETTLE_POLLS"; then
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
