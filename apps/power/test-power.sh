#!/usr/bin/env bash
# Fault injection for power.sh. Nothing here touches the live GPU, voxtype,
# or auto-cpufreq: every scenario runs in a mount namespace (unshare -rm)
# with a fake sysfs, a fake /proc, a fake /dev/dri/by-path, and PATH stubs
# for sudo, systemctl, auto-cpufreq, notify-send, logger, lsmod, nvidia-smi,
# and modprobe. Every stub call is logged and the tests assert on that log.
# The systemctl stub stands in for the systemd job manager: a system
# "start power-mode@<mode>.service" runs the --apply path under a lock, the
# way systemd serializes unit jobs, and the unit's Conflicts= is asserted
# separately against apps/power.nix.
#
# Mount order matters. mount(8) needs the real /proc/self/exe to bind over
# sysfs, so the sysfs binds happen first and the fake /proc bind goes last.
# The state file points into the scenario dir through the script's env
# override instead of mounting over /run, which would hide the profile
# binaries the namespace still needs.
#
# Run: apps/power/test-power.sh  (about a minute: the hanging-stub scenario
# spends the script's real 30 second auto-cpufreq timeout, and the unbound
# scenario spends its bounded bind retries.)

set -uo pipefail

SELF=$(readlink -f "$0")
SCRIPT_DIR=${SELF%/*}
POWER_SH=$SCRIPT_DIR/power.sh

if [ "${1:-}" = "--inner" ]; then
    # ---- inside the namespace: mount the fakes, then run the script ----
    mount --bind "$SCEN/device" /sys/bus/pci/devices/0000:01:00.0 || exit 99
    mount --bind "$SCEN/drivers" /sys/bus/pci/drivers || exit 99
    mount --bind "$SCEN/by-path" /dev/dri/by-path || exit 99
    mount --bind "$SCEN/rescan" /sys/bus/pci/rescan || exit 99
    if [ -d "$SCEN/backlight" ]; then
        mount --bind "$SCEN/backlight" /sys/class/backlight || exit 99
    fi
    mount --bind "$SCEN/proc" /proc || exit 99

    export PATH="$STUB_DIR:$PATH"
    export SESSION_USER=duskyelf
    export SUDO_USER=duskyelf
    export POWER_MODE_STATE_FILE="$SCEN/state.txt"
    export FAKE_DEVICE_DIR=/sys/bus/pci/devices/0000:01:00.0

    case "$INNER_ACTION" in
    apply)
        bash "$POWER_SH" --apply "$INNER_MODE" >"$SCEN/script.out" 2>"$SCEN/script.err"
        echo $? >"$SCEN/rc"
        ;;
    start)
        bash "$POWER_SH" "$INNER_MODE" >"$SCEN/script.out" 2>"$SCEN/script.err"
        echo $? >"$SCEN/rc"
        ;;
    screenpad)
        SCREENPAD_DEVICE=asus_fake bash "$POWER_SH" screenpad off >"$SCEN/script.out" 2>"$SCEN/script.err"
        echo $? >"$SCEN/rc"
        ;;
    concurrent)
        bash "$POWER_SH" performance >"$SCEN/script1.out" 2>"$SCEN/script1.err" &
        p1=$!
        bash "$POWER_SH" powersave >"$SCEN/script2.out" 2>"$SCEN/script2.err" &
        p2=$!
        wait "$p1"
        echo $? >"$SCEN/rc1"
        wait "$p2"
        echo $? >"$SCEN/rc2"
        ;;
    *)
        echo "unknown inner action" >&2
        exit 99
        ;;
    esac
    exit 0
fi

# ---- outer harness ----
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok() {
    PASS=$((PASS + 1))
    printf 'ok %s - %s\n' "$1" "$2"
}
not_ok() {
    FAIL=$((FAIL + 1))
    printf 'FAIL %s - %s\n' "$1" "$2"
}
check() {
    # check <scenario> <description> <command...>
    local scen=$1
    local desc=$2
    shift 2
    if "$@" >/dev/null 2>&1; then
        ok "$scen" "$desc"
    else
        not_ok "$scen" "$desc"
    fi
}
contains() { grep -qF -- "$2" "$1"; }
not_contains() { ! grep -qF -- "$2" "$1"; }
file_is() { [ -f "$1" ] && [ "$(cat "$1")" = "$2" ]; }
rc_is() { [ -f "$SCEN/rc" ] && [ "$(cat "$SCEN/rc")" = "$1" ]; }
no_remove_write() {
    # The fake remove file starts empty. Any write of 1 in any mode fails.
    [ ! -s "$SCEN/device/remove" ] && [ ! -s "$SCEN/rescan" ]
}
voxtype_active() { [ -f "$SCEN/stubstate/voxtype_active" ]; }
voxtype_inactive() { [ ! -f "$SCEN/stubstate/voxtype_active" ]; }

STUB_DIR=$WORK/stubs
mkdir -p "$STUB_DIR"

write_stub() {
    local name=$1
    cat >"$STUB_DIR/$name"
    chmod +x "$STUB_DIR/$name"
}

write_stub sudo <<'STUB'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$STUB_LOG"
if [ "${1:-}" = "-u" ]; then shift 2; fi
exec "$@"
STUB

write_stub systemctl <<'STUB'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"$STUB_LOG"
user=0
sub=
prev=
for a in "$@"; do
    case "$a" in
    --user) user=1 ;;
    -*) ;;
    *) [ -z "$sub" ] && sub=$a ;;
    esac
    prev=$a
done
if [ "$user" = 1 ]; then
    case "$sub" in
    stop)
        rm -f "$STUB_STATE/voxtype_active"
        exit 0
        ;;
    restart | start)
        if [ -f "$STUB_STATE/hang_systemctl" ]; then exec sleep 60; fi
        : >"$STUB_STATE/voxtype_active"
        exit 0
        ;;
    is-active)
        [ -f "$STUB_STATE/voxtype_active" ] && exit 0 || exit 3
        ;;
    esac
fi
# System start: emulate the systemd job manager. Run the apply path under a
# lock so two presses never overlap, and log the unit start and finish.
unit=
for a in "$@"; do
    case "$a" in
    power-mode@*.service) unit=$a ;;
    esac
done
mode=${unit#power-mode@}
mode=${mode%.service}
exec 9>>"$STUB_STATE/systemd.lock"
flock 9
printf 'systemd-start %s\n' "$mode" >>"$STUB_LOG"
"$POWER_SH" --apply "$mode" >>"$STUB_STATE/apply.out" 2>>"$STUB_STATE/apply.err"
rc=$?
printf 'systemd-done %s rc=%s\n' "$mode" "$rc" >>"$STUB_LOG"
exit "$rc"
STUB

write_stub auto-cpufreq <<'STUB'
#!/usr/bin/env bash
printf 'auto-cpufreq %s\n' "$*" >>"$STUB_LOG"
exec 9>>"$STUB_STATE/cpu.lock"
flock 9
cur=$(cat "$STUB_STATE/cpu.cur" 2>/dev/null || echo 0)
cur=$((cur + 1))
printf '%s' "$cur" >"$STUB_STATE/cpu.cur"
max=$(cat "$STUB_STATE/cpu.max" 2>/dev/null || echo 0)
if [ "$cur" -gt "$max" ]; then printf '%s' "$cur" >"$STUB_STATE/cpu.max"; fi
flock -u 9
exec 9>&-
if [ -f "$STUB_STATE/hang_cpu" ]; then exec sleep 60; fi
sleep "${STUB_CPU_SLEEP:-0}"
exec 9>>"$STUB_STATE/cpu.lock"
flock 9
cur=$(cat "$STUB_STATE/cpu.cur" 2>/dev/null || echo 1)
cur=$((cur - 1))
printf '%s' "$cur" >"$STUB_STATE/cpu.cur"
exit 0
STUB

write_stub notify-send <<'STUB'
#!/usr/bin/env bash
printf 'notify-send %s\n' "$*" >>"$STUB_LOG"
exit 0
STUB

write_stub logger <<'STUB'
#!/usr/bin/env bash
printf 'logger %s\n' "$*" >>"$STUB_LOG"
exit 0
STUB

write_stub lsmod <<'STUB'
#!/usr/bin/env bash
printf 'lsmod %s\n' "$*" >>"$STUB_LOG"
cat "$STUB_STATE/modules" 2>/dev/null
exit 0
STUB

write_stub nvidia-smi <<'STUB'
#!/usr/bin/env bash
printf 'nvidia-smi %s\n' "$*" >>"$STUB_LOG"
if [ -f "$STUB_STATE/smi_fail" ]; then exit 1; fi
echo "GPU 0: NVIDIA Fake (UUID: GPU-00000000-0000-0000-0000-000000000000)"
exit 0
STUB

write_stub modprobe <<'STUB'
#!/usr/bin/env bash
printf 'modprobe %s\n' "$*" >>"$STUB_LOG"
if [ -f "$STUB_STATE/hang_modprobe" ]; then exec sleep 60; fi
for a in "$@"; do
    case "$a" in
    -*) ;;
    *)
        grep -q "^$a " "$STUB_STATE/modules" 2>/dev/null || echo "$a 1 0" >>"$STUB_STATE/modules"
        if [ "$a" = "nvidia" ]; then
            # A real load probes the present card and binds it.
            ln -sfn ../../../bus/pci/drivers/nvidia "$FAKE_DEVICE_DIR/driver"
        fi
        ;;
    esac
done
exit 0
STUB

all_modules='nvidia 1 0
nvidia_uvm 1 0
nvidia_modeset 1 0
nvidia_drm 1 0
i915 1 0'

prepare() {
    # prepare <name> : fresh fake sysfs with the card bound, PM on, all
    # modules loaded, by-path pointing at renderD137.
    SCEN=$WORK/$1
    mkdir -p "$SCEN/device/power" "$SCEN/drivers/nvidia" "$SCEN/by-path" \
        "$SCEN/proc" "$SCEN/stubstate"
    : >"$SCEN/device/remove"
    printf 'on\n' >"$SCEN/device/power/control"
    : >"$SCEN/drivers/nvidia/bind"
    : >"$SCEN/rescan"
    ln -sfn ../../../bus/pci/drivers/nvidia "$SCEN/device/driver"
    ln -sfn ../../renderD137 "$SCEN/by-path/pci-0000:01:00.0-render"
    printf '%s\n' "$all_modules" >"$SCEN/stubstate/modules"
    : >"$SCEN/stub.log"
}

run_scen() {
    # run_scen <inner-action> [mode] ; uses $SCEN prepared by prepare.
    local action=$1
    local mode=${2:-}
    rm -f "$SCEN/rc" "$SCEN/rc1" "$SCEN/rc2" "$SCEN/state.txt"
    unshare -rm env \
        SCEN="$SCEN" \
        STUB_DIR="$STUB_DIR" \
        STUB_STATE="$SCEN/stubstate" \
        STUB_LOG="$SCEN/stub.log" \
        STUB_CPU_SLEEP="${STUB_CPU_SLEEP:-0}" \
        POWER_SH="$POWER_SH" \
        INNER_ACTION="$action" \
        INNER_MODE="$mode" \
        PATH="$PATH" \
        bash "$SELF" --inner >"$SCEN/inner.out" 2>"$SCEN/inner.err"
    local irc=$?
    if [ "$irc" != 0 ]; then
        printf 'inner runner failed rc=%s for %s (see below)\n' "$irc" "$SCEN" >&2
        sed 's/^/  inner: /' "$SCEN/inner.err" >&2
    fi
}

echo "== performance: already bound, GPU ok =="
prepare perf-bound
: >"$SCEN/stubstate/voxtype_active"
run_scen apply performance
check perf-bound "rc 0" rc_is 0
check perf-bound "voxtype restart never called" not_contains "$SCEN/stub.log" "restart voxtype"
check perf-bound "voxtype still on" voxtype_active
check perf-bound "no modprobe call" not_contains "$SCEN/stub.log" "modprobe "
check perf-bound "no remove or rescan write" no_remove_write
check perf-bound "state success" contains "$SCEN/state.txt" "result=success"
check perf-bound "success notified" contains "$SCEN/stub.log" "notify-send Power Mode Switched to performance mode"

echo "== performance: present but unbound, bind never lands =="
prepare perf-unbound
rm -f "$SCEN/device/driver"
run_scen apply performance
check perf-unbound "rc nonzero" rc_is 1
check perf-unbound "bind write attempted with the PCI id" file_is "$SCEN/drivers/nvidia/bind" "0000:01:00.0"
check perf-unbound "voxtype start never called" not_contains "$SCEN/stub.log" "restart voxtype"
check perf-unbound "voxtype stays off" voxtype_inactive
check perf-unbound "no remove or rescan write" no_remove_write
check perf-unbound "state degraded" contains "$SCEN/state.txt" "result=degraded"
check perf-unbound "failure notified" contains "$SCEN/stub.log" "notify-send Power Mode Switch to performance failed"

echo "== performance: present, unbound, modules missing, load binds it =="
prepare perf-load
rm -f "$SCEN/device/driver"
printf 'i915 1 0\n' >"$SCEN/stubstate/modules"
: >"$SCEN/stubstate/voxtype_active"
run_scen apply performance
check perf-load "rc 0" rc_is 0
check perf-load "modprobe nvidia called" contains "$SCEN/stub.log" "modprobe nvidia"
check perf-load "voxtype restart never called" not_contains "$SCEN/stub.log" "restart voxtype"
check perf-load "voxtype still on" voxtype_active
check perf-load "no remove or rescan write" no_remove_write

echo "== powersave: writes runtime PM auto and verifies =="
prepare powersave-pm
: >"$SCEN/stubstate/voxtype_active"
run_scen apply powersave
check powersave-pm "rc 0" rc_is 0
check powersave-pm "runtime PM reads auto" file_is "$SCEN/device/power/control" "auto"
check powersave-pm "voxtype stop never called" not_contains "$SCEN/stub.log" "stop voxtype"
check powersave-pm "voxtype still on" voxtype_active
check powersave-pm "cpu reset called" contains "$SCEN/stub.log" "auto-cpufreq --force reset"
check powersave-pm "no remove or rescan write" no_remove_write
check powersave-pm "state success" contains "$SCEN/state.txt" "result=success"

echo "== powersave: refuses unchanged while another holder holds the card =="
prepare powersave-refuse
setsid bash -c 'sleep 60 & printf %s "$!" >"$1"' _ "$SCEN/ollama.pid" >/dev/null 2>&1
holder_pid=$(cat "$SCEN/ollama.pid")
mkdir -p "$SCEN/proc/$holder_pid/fd"
printf 'ollama\n' >"$SCEN/proc/$holder_pid/comm"
ln -sfn /dev/dri/renderD137 "$SCEN/proc/$holder_pid/fd/3"
: >"$SCEN/stubstate/voxtype_active"
run_scen apply powersave
check powersave-refuse "rc nonzero" rc_is 1
check powersave-refuse "voxtype stop never called" not_contains "$SCEN/stub.log" "stop voxtype"
check powersave-refuse "cpu never touched" not_contains "$SCEN/stub.log" "auto-cpufreq "
check powersave-refuse "runtime PM unchanged" file_is "$SCEN/device/power/control" "on"
check powersave-refuse "voxtype still on" voxtype_active
check powersave-refuse "state degraded" contains "$SCEN/state.txt" "result=degraded"
kill "$holder_pid" 2>/dev/null || true

echo "== powersave: kills the known RDD holder and waits for exit =="
prepare powersave-rdd
setsid bash -c 'sleep 60 & printf %s "$!" >"$1"' _ "$SCEN/rdd.pid" >/dev/null 2>&1
rdd_pid=$(cat "$SCEN/rdd.pid")
mkdir -p "$SCEN/proc/$rdd_pid/fd"
printf 'RDD Process\n' >"$SCEN/proc/$rdd_pid/comm"
ln -sfn /dev/dri/renderD137 "$SCEN/proc/$rdd_pid/fd/3"
: >"$SCEN/stubstate/voxtype_active"
run_scen apply powersave
check powersave-rdd "rc 0" rc_is 0
check powersave-rdd "holder pid dead" bash -c "! kill -0 $rdd_pid 2>/dev/null"
check powersave-rdd "voxtype stop never called" not_contains "$SCEN/stub.log" "stop voxtype"
check powersave-rdd "voxtype still on" voxtype_active
check powersave-rdd "runtime PM reads auto" file_is "$SCEN/device/power/control" "auto"
kill "$rdd_pid" 2>/dev/null || true

echo "== hanging auto-cpufreq: degraded, nonzero, voxtype left as seeded =="
prepare perf-hang
: >"$SCEN/stubstate/hang_cpu"
: >"$SCEN/stubstate/voxtype_active"
hang_start=$EPOCHSECONDS
run_scen apply performance
hang_elapsed=$((EPOCHSECONDS - hang_start))
check perf-hang "rc nonzero" rc_is 1
check perf-hang "voxtype start never called" not_contains "$SCEN/stub.log" "restart voxtype"
check perf-hang "voxtype stop never called" not_contains "$SCEN/stub.log" "stop voxtype"
check perf-hang "voxtype still on" voxtype_active
check perf-hang "state degraded" contains "$SCEN/state.txt" "result=degraded"
check perf-hang "no remove or rescan write" no_remove_write
if [ "$hang_elapsed" -ge 25 ] && [ "$hang_elapsed" -lt 50 ]; then
    ok perf-hang "ended near the 30s timeout (${hang_elapsed}s)"
else
    not_ok perf-hang "ended near the 30s timeout (${hang_elapsed}s)"
fi

echo "== concurrent presses through the starter: one switch at a time =="
prepare concurrent
printf 'auto\n' >"$SCEN/device/power/control"
: >"$SCEN/stubstate/voxtype_active"
STUB_CPU_SLEEP=2 run_scen concurrent
check concurrent "first press rc 0" file_is "$SCEN/rc1" "0"
check concurrent "second press rc 0" file_is "$SCEN/rc2" "0"
check concurrent "auto-cpufreq never ran twice at once" file_is "$SCEN/stubstate/cpu.max" "1"
check concurrent "both units started through systemctl" bash -c "grep -q 'systemd-start performance' '$SCEN/stub.log' && grep -q 'systemd-start powersave' '$SCEN/stub.log'"
check concurrent "no remove or rescan write" no_remove_write

echo "== screenpad off writes bl_power 4 =="
prepare screenpad
mkdir -p "$SCEN/backlight/asus_fake"
printf '0\n' >"$SCEN/backlight/asus_fake/bl_power"
run_scen screenpad
check screenpad "rc 0" rc_is 0
check screenpad "bl_power reads 4" file_is "$SCEN/backlight/asus_fake/bl_power" "4"

echo "== unit shape in apps/power.nix =="
check unit "TimeoutStartSec 90" grep -q "TimeoutStartSec = 90" "$SCRIPT_DIR/../power.nix"
check unit "template ExecStart with --apply %i" grep -q 'ExecStart = "${hostConfig.powerScriptPath} --apply %i"' "$SCRIPT_DIR/../power.nix"
check unit "instances conflict with each other" bash -c "grep -q 'power-mode@performance.service' '$SCRIPT_DIR/../power.nix' && grep -q 'power-mode@ultra-powersave.service' '$SCRIPT_DIR/../power.nix'"
check unit "no PCI remove path in script" not_contains "$POWER_SH" "/remove"
check unit "no rescan path in script" not_contains "$POWER_SH" "/rescan"
check unit "no modprobe unload in script" not_contains "$POWER_SH" "modprobe -r"
check unit "no hardcoded renderD number in script" bash -c "! grep -Eq 'renderD[0-9]' '$POWER_SH'"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
