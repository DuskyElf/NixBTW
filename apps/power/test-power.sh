#!/usr/bin/env bash
# Fault injection for power.sh. Nothing here touches the live GPU, voxtype,
# or auto-cpufreq: every scenario runs in a mount namespace (unshare -rm)
# with a fake sysfs, a fake /proc, a fake /dev/dri/by-path, and PATH stubs
# for sudo, systemctl, auto-cpufreq, notify-send, logger, lsmod, nvidia-smi,
# modprobe, and tee (the tee stub also simulates the kernel effect of writing
# nvidia/unbind or nvidia/bind on the fake device's driver link). Every stub
# call is logged and the tests assert on that log. The systemctl stub stands
# in for the systemd job manager: a system
# "start --no-block power-mode@<mode>.service" snapshots the status file before
# running the --apply path under a lock, the way systemd serializes unit jobs,
# and the unit's Conflicts= is asserted separately against apps/power.nix.
#
# Mount order matters. mount(8) needs the real /proc/self/exe to bind over
# sysfs, so the sysfs binds happen first and the fake /proc bind goes last.
# The state file points into the scenario dir through the script's env
# override instead of mounting over /run, which would hide the profile
# binaries the namespace still needs.
#
# Run: apps/power/test-power.sh  (about two minutes: the hanging-stub scenario
# spends the script's real 30 second auto-cpufreq timeout, the no-settle
# screenpad scenario spends three full readback windows, and the unbound and
# mismatch scenarios spend their bounded bind/unbind poll windows.)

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
        SCREENPAD_DEVICE=asus_fake \
            SCREENPAD_BL_POWER=/sys/class/backlight/asus_fake/bl_power \
            SCREENPAD_LIT=0 \
            SCREENPAD_BLANKED=4 \
            bash "$POWER_SH" screenpad "$INNER_MODE" >"$SCEN/script.out" 2>"$SCEN/script.err"
        echo $? >"$SCEN/rc"
        ;;
    screenpad-inert)
        # The checkout copy with no baked values: it must refuse, not guess.
        bash "$POWER_SH" screenpad off >"$SCEN/script.out" 2>"$SCEN/script.err"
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
if [ -f "$STUB_STATE/fail_start" ]; then
    exit 1
fi
# System start: emulate the systemd job manager. Snapshot the status file the
# starter wrote before the unit runs, then run the apply path under a lock so
# two presses never overlap, and log the unit start and finish.
unit=
no_block=0
for a in "$@"; do
    case "$a" in
    --no-block) no_block=1 ;;
    power-mode@*.service) unit=$a ;;
    esac
done
if [ -n "${POWER_MODE_STATE_FILE:-}" ] && [ -f "$POWER_MODE_STATE_FILE" ]; then
    cp "$POWER_MODE_STATE_FILE" "$STUB_STATE/state_at_start" 2>/dev/null || true
fi
mode=${unit#power-mode@}
mode=${mode%.service}
exec 9>>"$STUB_STATE/systemd.lock"
flock 9
printf 'systemd-start %s\n' "$mode" >>"$STUB_LOG"
"$POWER_SH" --apply "$mode" >>"$STUB_STATE/apply.out" 2>>"$STUB_STATE/apply.err"
rc=$?
printf 'systemd-done %s rc=%s\n' "$mode" "$rc" >>"$STUB_LOG"
# --no-block returns once the job is queued, not when the unit finishes.
if [ "$no_block" = 1 ]; then exit 0; fi
exit "$rc"
STUB

write_stub auto-cpufreq <<'STUB'
#!/usr/bin/env bash
printf 'auto-cpufreq %s\n' "$*" >>"$STUB_LOG"
if [ -n "${POWER_MODE_STATE_FILE:-}" ] && [ -f "$POWER_MODE_STATE_FILE" ]; then
    cp "$POWER_MODE_STATE_FILE" "$STUB_STATE/state_at_cpu" 2>/dev/null || true
fi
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
if [ ! -L "$FAKE_DEVICE_DIR/driver" ]; then
    echo "No devices were found"
    exit 6
fi
echo "GPU 0: NVIDIA Fake (UUID: GPU-00000000-0000-0000-0000-000000000000)"
exit 0
STUB

write_stub tee <<'STUB'
#!/usr/bin/env bash
printf 'tee %s\n' "$*" >>"$STUB_LOG"
path=$1
[ "$#" -gt 1 ] && path=${@: -1}
case "$path" in
*/drivers/nvidia/unbind)
    if [ -f "$STUB_STATE/busy_unbind" ]; then
        cat >/dev/null
        echo "tee: $path: Device or resource busy" >&2
        exit 1
    fi
    cat >"$path" || exit 1
    if [ -f "$STUB_STATE/unbind_no_effect" ]; then exit 0; fi
    if [ "$(cat "$path")" = "0000:01:00.0" ]; then
        rm -f "$FAKE_DEVICE_DIR/driver"
    fi
    exit 0
    ;;
*/drivers/nvidia/bind)
    cat >"$path" || exit 1
    if [ -f "$STUB_STATE/bind_auto" ] && [ "$(cat "$path")" = "0000:01:00.0" ]; then
        ln -sfn ../../../bus/pci/drivers/nvidia "$FAKE_DEVICE_DIR/driver"
    fi
    exit 0
    ;;
*/bl_power)
    if [ -f "$STUB_STATE/no_settle_bl_power" ]; then
        # Accept the write but leave the file unchanged, so the readback poll
        # never sees the wanted value.
        cat >/dev/null
        exit 0
    fi
    if [ -f "$STUB_STATE/fail_bl_power" ]; then
        cat >/dev/null
        echo "tee: $path: Permission denied" >&2
        exit 1
    fi
    cat >"$path"
    exit 0
    ;;
esac
cat >"$path"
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
    : >"$SCEN/drivers/nvidia/unbind"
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
check perf-bound "state success" contains "$SCEN/state.txt" "state=success"
check perf-bound "status carries mode and driver" bash -c "grep -q '^mode=performance$' '$SCEN/state.txt' && grep -q '^driver=nvidia$' '$SCEN/state.txt'"
check perf-bound "working status written during a step" bash -c "grep -q '^state=working$' '$SCEN/stubstate/state_at_cpu' && grep -q 'auto-cpufreq' '$SCEN/stubstate/state_at_cpu'"
check perf-bound "status file is world readable" test "$(stat -c %a "$SCEN/state.txt")" = 644
check perf-bound "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

echo "== performance: present but unbound, bind never lands =="
prepare perf-unbound
rm -f "$SCEN/device/driver"
run_scen apply performance
check perf-unbound "rc nonzero" rc_is 1
check perf-unbound "bind write attempted with the PCI id" file_is "$SCEN/drivers/nvidia/bind" "0000:01:00.0"
check perf-unbound "voxtype start never called" not_contains "$SCEN/stub.log" "restart voxtype"
check perf-unbound "voxtype stays off" voxtype_inactive
check perf-unbound "no remove or rescan write" no_remove_write
check perf-unbound "state failed" contains "$SCEN/state.txt" "state=failed"
check perf-unbound "detail explains the bind failure" contains "$SCEN/state.txt" "not bound to nvidia"
check perf-unbound "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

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

echo "== powersave: unbinds nvidia driver and verifies nvidia-smi sees no device =="
prepare powersave-unbind
: >"$SCEN/stubstate/voxtype_active"
run_scen apply powersave
check powersave-unbind "rc 0" rc_is 0
check powersave-unbind "unbind got the PCI id" file_is "$SCEN/drivers/nvidia/unbind" "0000:01:00.0"
check powersave-unbind "driver link is gone" bash -c "[ ! -L '$SCEN/device/driver' ]"
check powersave-unbind "runtime PM claim dropped (stays on)" file_is "$SCEN/device/power/control" "on"
check powersave-unbind "voxtype stop never called" not_contains "$SCEN/stub.log" "stop voxtype"
check powersave-unbind "voxtype still on" voxtype_active
check powersave-unbind "cpu reset called" contains "$SCEN/stub.log" "auto-cpufreq --force reset"
check powersave-unbind "no remove or rescan write" no_remove_write
check powersave-unbind "state success" contains "$SCEN/state.txt" "state=success"
check powersave-unbind "state records unbound driver" bash -c "grep -q '^driver=none$' '$SCEN/state.txt' && grep -q '^nvidia_smi=fail$' '$SCEN/state.txt'"
check powersave-unbind "working status written at a step" bash -c "grep -q '^state=working$' '$SCEN/stubstate/state_at_cpu' && grep -q auto-cpufreq '$SCEN/stubstate/state_at_cpu'"
check powersave-unbind "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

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
check powersave-refuse "unbind not written" bash -c "[ ! -s '$SCEN/drivers/nvidia/unbind' ]"
check powersave-refuse "voxtype still on" voxtype_active
check powersave-refuse "state failed" contains "$SCEN/state.txt" "state=failed"
check powersave-refuse "failure detail names holder pid and comm" contains "$SCEN/state.txt" "$holder_pid:ollama"
check powersave-refuse "other holder still alive" bash -c "kill -0 $holder_pid 2>/dev/null"
check powersave-refuse "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"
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
check powersave-rdd "driver unbound after RDD kill" bash -c "[ ! -L '$SCEN/device/driver' ]"
check powersave-rdd "state success" contains "$SCEN/state.txt" "state=success"
kill "$rdd_pid" 2>/dev/null || true

echo "== powersave: unbind refusal fails degraded and does not claim success =="
prepare powersave-busy
: >"$SCEN/stubstate/busy_unbind"
: >"$SCEN/stubstate/voxtype_active"
run_scen apply powersave
check powersave-busy "rc nonzero" rc_is 1
check powersave-busy "state failed" contains "$SCEN/state.txt" "state=failed"
check powersave-busy "detail mentions unbind refusal" contains "$SCEN/state.txt" "refused or timed out"
check powersave-busy "driver link still present" bash -c "[ -L '$SCEN/device/driver' ]"
check powersave-busy "no success record" not_contains "$SCEN/state.txt" "state=success"
check powersave-busy "voxtype still on" voxtype_active
check powersave-busy "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

echo "== powersave: unbind write lands but driver link stays, fails degraded =="
prepare powersave-stuck
: >"$SCEN/stubstate/unbind_no_effect"
run_scen apply powersave
check powersave-stuck "rc nonzero" rc_is 1
check powersave-stuck "state failed" contains "$SCEN/state.txt" "state=failed"
check powersave-stuck "detail says driver link stayed" contains "$SCEN/state.txt" "driver link stayed on nvidia"
check powersave-stuck "no success record" not_contains "$SCEN/state.txt" "state=success"
check powersave-stuck "driver link still present" bash -c "[ -L '$SCEN/device/driver' ]"

echo "== ultra-powersave: cpu powersave and driver unbind =="
prepare ultra-unbind
: >"$SCEN/stubstate/voxtype_active"
run_scen apply ultra-powersave
check ultra-unbind "rc 0" rc_is 0
check ultra-unbind "cpu powersave called" contains "$SCEN/stub.log" "auto-cpufreq --force powersave"
check ultra-unbind "driver unbound" bash -c "[ ! -L '$SCEN/device/driver' ]"
check ultra-unbind "unbind got the PCI id" file_is "$SCEN/drivers/nvidia/unbind" "0000:01:00.0"
check ultra-unbind "state success" contains "$SCEN/state.txt" "state=success"

echo "== powersave unbind then performance rebind through the bind path =="
prepare powersave-rebind
run_scen apply powersave
check powersave-rebind "powersave rc 0" rc_is 0
check powersave-rebind "driver unbound" bash -c "[ ! -L '$SCEN/device/driver' ]"
: >"$SCEN/stubstate/bind_auto"
run_scen apply performance
check powersave-rebind "performance rc 0" rc_is 0
check powersave-rebind "bind got the PCI id" file_is "$SCEN/drivers/nvidia/bind" "0000:01:00.0"
check powersave-rebind "driver bound to nvidia" bash -c "[ -L '$SCEN/device/driver' ]"
check powersave-rebind "runtime PM on" file_is "$SCEN/device/power/control" "on"
check powersave-rebind "state success" contains "$SCEN/state.txt" "state=success"
check powersave-rebind "state driver nvidia" contains "$SCEN/state.txt" "driver=nvidia"
check powersave-rebind "modules stayed loaded, no modprobe" not_contains "$SCEN/stub.log" "modprobe "
check powersave-rebind "no remove or rescan write" no_remove_write

echo "== starter: writes starting before the unit and queues with --no-block =="
prepare starter-start
run_scen start performance
check starter-start "rc 0" rc_is 0
check starter-start "systemctl called with --no-block" contains "$SCEN/stub.log" "systemctl start --no-block power-mode@performance.service"
check starter-start "state before unit was starting with mode" bash -c "grep -q '^state=starting$' '$SCEN/stubstate/state_at_start' && grep -q '^mode=performance$' '$SCEN/stubstate/state_at_start'"
check starter-start "unit applied to success" contains "$SCEN/state.txt" "state=success"
check starter-start "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

echo "== starter: refused queue writes failed status with mode =="
prepare starter-fail
: >"$SCEN/stubstate/fail_start"
run_scen start powersave
check starter-fail "rc nonzero" rc_is 1
check starter-fail "state failed, mode preserved" bash -c "grep -q '^state=failed$' '$SCEN/state.txt' && grep -q '^mode=powersave$' '$SCEN/state.txt'"
check starter-fail "step names the queue failure" contains "$SCEN/state.txt" "could not queue"
check starter-fail "detail names systemctl exit" contains "$SCEN/state.txt" "exited 1"
check starter-fail "apply never ran" not_contains "$SCEN/stub.log" "systemd-start"
check starter-fail "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"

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
check perf-hang "state failed" contains "$SCEN/state.txt" "state=failed"
check perf-hang "no remove or rescan write" no_remove_write
check perf-hang "no notify-send call" not_contains "$SCEN/stub.log" "notify-send"
if [ "$hang_elapsed" -ge 25 ] && [ "$hang_elapsed" -lt 50 ]; then
    ok perf-hang "ended near the 30s timeout (${hang_elapsed}s)"
else
    not_ok perf-hang "ended near the 30s timeout (${hang_elapsed}s)"
fi

echo "== concurrent presses through the starter: one switch at a time =="
prepare concurrent
printf 'auto\n' >"$SCEN/device/power/control"
: >"$SCEN/stubstate/bind_auto"
: >"$SCEN/stubstate/voxtype_active"
STUB_CPU_SLEEP=2 run_scen concurrent
check concurrent "first press rc 0" file_is "$SCEN/rc1" "0"
check concurrent "second press rc 0" file_is "$SCEN/rc2" "0"
check concurrent "auto-cpufreq never ran twice at once" file_is "$SCEN/stubstate/cpu.max" "1"
check concurrent "both units started through systemctl" bash -c "grep -q 'systemd-start performance' '$SCEN/stub.log' && grep -q 'systemd-start powersave' '$SCEN/stub.log'"
check concurrent "no remove or rescan write" no_remove_write

echo "== screenpad off writes the blanked value =="
prepare screenpad-off
mkdir -p "$SCEN/backlight/asus_fake"
printf '0\n' >"$SCEN/backlight/asus_fake/bl_power"
run_scen screenpad off
check screenpad-off "rc 0" rc_is 0
check screenpad-off "bl_power reads 4" file_is "$SCEN/backlight/asus_fake/bl_power" "4"

echo "== screenpad on writes the lit value =="
prepare screenpad-on
mkdir -p "$SCEN/backlight/asus_fake"
printf '4\n' >"$SCEN/backlight/asus_fake/bl_power"
run_scen screenpad on
check screenpad-on "rc 0" rc_is 0
check screenpad-on "bl_power reads 0" file_is "$SCEN/backlight/asus_fake/bl_power" "0"

echo "== screenpad refused write reports failure =="
prepare screenpad-refuse
mkdir -p "$SCEN/backlight/asus_fake"
printf '0\n' >"$SCEN/backlight/asus_fake/bl_power"
: >"$SCEN/stubstate/fail_bl_power"
run_scen screenpad off
check screenpad-refuse "rc nonzero" rc_is 1
check screenpad-refuse "bl_power unchanged" file_is "$SCEN/backlight/asus_fake/bl_power" "0"
check screenpad-refuse "error names the unsettled value" contains "$SCEN/script.err" "did not settle bl_power to 4"

echo "== screenpad write lands but never settles =="
prepare screenpad-no-settle
mkdir -p "$SCEN/backlight/asus_fake"
printf '0\n' >"$SCEN/backlight/asus_fake/bl_power"
: >"$SCEN/stubstate/no_settle_bl_power"
run_scen screenpad off
check screenpad-no-settle "rc nonzero" rc_is 1
check screenpad-no-settle "bl_power unchanged" file_is "$SCEN/backlight/asus_fake/bl_power" "0"
check screenpad-no-settle "error names the unsettled value" contains "$SCEN/script.err" "did not settle bl_power to 4"

echo "== screenpad with no baked values refuses =="
prepare screenpad-inert
run_scen screenpad-inert
check screenpad-inert "rc nonzero" rc_is 1
check screenpad-inert "error points at the root copy" contains "$SCEN/script.err" "use the root copy"

echo "== unit shape in apps/power.nix =="
check unit "TimeoutStartSec 90" grep -q "TimeoutStartSec = 90" "$SCRIPT_DIR/../power.nix"
check unit "template ExecStart with --apply %i" grep -q 'ExecStart = "${hostConfig.powerScriptPath} --apply %i"' "$SCRIPT_DIR/../power.nix"
check unit "instances conflict with each other" bash -c "grep -q 'power-mode@performance.service' '$SCRIPT_DIR/../power.nix' && grep -q 'power-mode@ultra-powersave.service' '$SCRIPT_DIR/../power.nix'"
check unit "no PCI remove path in script" not_contains "$POWER_SH" "/remove"
check unit "no rescan path in script" not_contains "$POWER_SH" "/rescan"
check unit "no modprobe unload in script" not_contains "$POWER_SH" "modprobe -r"
check unit "no hardcoded renderD number in script" bash -c "! grep -Eq 'renderD[0-9]' '$POWER_SH'"
check unit "findutils runtime input" grep -q "pkgs.findutils" "$SCRIPT_DIR/../power.nix"
check unit "no libnotify runtime input" bash -c "! grep -q 'pkgs.libnotify' '$SCRIPT_DIR/../power.nix'"
check unit "no notify-send call in script" not_contains "$POWER_SH" "notify-send"
check unit "starter uses systemctl --no-block" contains "$POWER_SH" "systemctl start --no-block"
check unit "unbind path present" contains "$POWER_SH" "nvidia/unbind"
check unit "fast find scan present" contains "$POWER_SH" "-lname '/dev/nvidia*'"
check unit "write_state is atomic via mv" contains "$POWER_SH" 'mv -f "$tmp" "$STATE_FILE"'
# The bash scenarios inject the encodings, so they prove power.sh's mapping but
# not the values it is handed. These pin the one declaration and its baking: a
# swap here would blank the panel on "on" while every scenario still passed.
check unit "contract keeps 0 lit" grep -q 'lit = 0;' "$SCRIPT_DIR/../screenpad/default.nix"
check unit "contract keeps 4 blanked" grep -q 'blanked = 4;' "$SCRIPT_DIR/../screenpad/default.nix"
check unit "root copy takes lit from the contract" grep -q 'SCREENPAD_LIT=${toString screenpad.lit}' "$SCRIPT_DIR/../power.nix"
check unit "root copy takes blanked from the contract" grep -q 'SCREENPAD_BLANKED=${toString screenpad.blanked}' "$SCRIPT_DIR/../power.nix"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
