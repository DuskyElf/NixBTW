#!/usr/bin/env bash
# Runs in a mount namespace (unshare -rm) with fake sysfs/proc and PATH stubs; never touches the live GPU or system services.
set -uo pipefail

SELF=$(readlink -f "$0")
SCRIPT_DIR=${SELF%/*}
POWER_SH=$SCRIPT_DIR/power.sh

# Keep the real sleep and timeout for the stubs that need them; the namespace
# PATH below shadows both so power.sh's poll and hang windows run at full
# speed without changing the script under test.
REAL_SLEEP=${REAL_SLEEP:-$(command -v sleep)}
REAL_TIMEOUT=${REAL_TIMEOUT:-$(command -v timeout)}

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
      bash "$POWER_SH" --apply "$INNER_MODE" > "$SCEN/script.out" 2> "$SCEN/script.err"
      echo $? > "$SCEN/rc"
      ;;
    start)
      bash "$POWER_SH" "$INNER_MODE" > "$SCEN/script.out" 2> "$SCEN/script.err"
      echo $? > "$SCEN/rc"
      ;;
    screenpad)
      SCREENPAD_DEVICE=asus_fake \
        SCREENPAD_BL_POWER=/sys/class/backlight/asus_fake/bl_power \
        SCREENPAD_LIT=0 \
        SCREENPAD_BLANKED=4 \
        bash "$POWER_SH" screenpad "$INNER_MODE" > "$SCEN/script.out" 2> "$SCEN/script.err"
      echo $? > "$SCEN/rc"
      ;;
    screenpad-inert)
      # The checkout copy with no baked values: it must refuse, not guess.
      bash "$POWER_SH" screenpad off > "$SCEN/script.out" 2> "$SCEN/script.err"
      echo $? > "$SCEN/rc"
      ;;
    concurrent)
      bash "$POWER_SH" performance > "$SCEN/script1.out" 2> "$SCEN/script1.err" &
      p1=$!
      bash "$POWER_SH" powersave > "$SCEN/script2.out" 2> "$SCEN/script2.err" &
      p2=$!
      wait "$p1"
      echo $? > "$SCEN/rc1"
      wait "$p2"
      echo $? > "$SCEN/rc2"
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
  if "$@" > /dev/null 2>&1; then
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
daemon_active() { [ -f "$SCEN/stubstate/daemon_active" ]; }
daemon_inactive() { [ ! -f "$SCEN/stubstate/daemon_active" ]; }

STUB_DIR=$WORK/stubs
mkdir -p "$STUB_DIR"

write_stub() {
  local name=$1
  cat > "$STUB_DIR/$name"
  chmod +x "$STUB_DIR/$name"
}

write_stub sudo << 'STUB'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$STUB_LOG"
if [ "${1:-}" = "-u" ]; then shift 2; fi
exec "$@"
STUB

write_stub systemctl << 'STUB'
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
        rm -f "$STUB_STATE/daemon_active"
        exit 0
        ;;
    restart | start)
        if [ -f "$STUB_STATE/hang_systemctl" ]; then exec "$REAL_SLEEP" 60; fi
        : >"$STUB_STATE/daemon_active"
        exit 0
        ;;
    is-active)
        [ -f "$STUB_STATE/daemon_active" ] && exit 0 || exit 3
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

write_stub auto-cpufreq << 'STUB'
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
if [ -f "$STUB_STATE/hang_cpu" ]; then exec "$REAL_SLEEP" 60; fi
"$REAL_SLEEP" "${STUB_CPU_SLEEP:-0}"
exec 9>>"$STUB_STATE/cpu.lock"
flock 9
cur=$(cat "$STUB_STATE/cpu.cur" 2>/dev/null || echo 1)
cur=$((cur - 1))
printf '%s' "$cur" >"$STUB_STATE/cpu.cur"
exit 0
STUB

write_stub notify-send << 'STUB'
#!/usr/bin/env bash
printf 'notify-send %s\n' "$*" >>"$STUB_LOG"
exit 0
STUB

write_stub logger << 'STUB'
#!/usr/bin/env bash
printf 'logger %s\n' "$*" >>"$STUB_LOG"
exit 0
STUB

write_stub lsmod << 'STUB'
#!/usr/bin/env bash
printf 'lsmod %s\n' "$*" >>"$STUB_LOG"
cat "$STUB_STATE/modules" 2>/dev/null
exit 0
STUB

write_stub nvidia-smi << 'STUB'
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

write_stub tee << 'STUB'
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

write_stub modprobe << 'STUB'
#!/usr/bin/env bash
printf 'modprobe %s\n' "$*" >>"$STUB_LOG"
if [ -f "$STUB_STATE/hang_modprobe" ]; then exec "$REAL_SLEEP" 60; fi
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

write_stub sleep << 'STUB'
#!/usr/bin/env bash
exit 0
STUB

write_stub timeout << 'STUB'
#!/usr/bin/env bash
seconds=$1
shift
case "$seconds ${1:-}" in
    "30 auto-cpufreq")
        [ -f "${STUB_STATE:-}/hang_cpu" ] && seconds=0.2
        ;;
    "30 modprobe")
        [ -f "${STUB_STATE:-}/hang_modprobe" ] && seconds=0.2
        ;;
    "10 systemctl")
        [ -f "${STUB_STATE:-}/hang_systemctl" ] && seconds=0.2
        ;;
esac
exec "$REAL_TIMEOUT" "$seconds" "$@"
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
  : > "$SCEN/device/remove"
  printf 'on\n' > "$SCEN/device/power/control"
  : > "$SCEN/drivers/nvidia/bind"
  : > "$SCEN/drivers/nvidia/unbind"
  : > "$SCEN/rescan"
  ln -sfn ../../../bus/pci/drivers/nvidia "$SCEN/device/driver"
  ln -sfn ../../renderD137 "$SCEN/by-path/pci-0000:01:00.0-render"
  printf '%s\n' "$all_modules" > "$SCEN/stubstate/modules"
  : > "$SCEN/stub.log"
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
    REAL_SLEEP="$REAL_SLEEP" \
    REAL_TIMEOUT="$REAL_TIMEOUT" \
    POWER_SH="$POWER_SH" \
    INNER_ACTION="$action" \
    INNER_MODE="$mode" \
    PATH="$PATH" \
    bash "$SELF" --inner > "$SCEN/inner.out" 2> "$SCEN/inner.err"
  local irc=$?
  if [ "$irc" != 0 ]; then
    printf 'inner runner failed rc=%s for %s (see below)\n' "$irc" "$SCEN" >&2
    sed 's/^/  inner: /' "$SCEN/inner.err" >&2
  fi
}

if unshare -rm true 2> /dev/null; then

  echo "== performance: already bound, GPU ok =="
  prepare perf-bound
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply performance
  check perf-bound "rc 0" rc_is 0
  check perf-bound "daemon still on, never restarted" bash -c "[ -f '$SCEN/stubstate/daemon_active' ] && ! grep -q 'restart daemon' '$SCEN/stub.log'"
  check perf-bound "no remove or rescan write" no_remove_write
  check perf-bound "state success carries mode and driver" bash -c "grep -q '^state=success$' '$SCEN/state.txt' && grep -q '^mode=performance$' '$SCEN/state.txt' && grep -q '^driver=nvidia$' '$SCEN/state.txt'"

  echo "== performance: present but unbound =="
  prepare perf-unbound
  rm -f "$SCEN/device/driver"
  run_scen apply performance
  check perf-unbound "rc nonzero when the bind never lands" rc_is 1
  check perf-unbound "bind write attempted with the PCI id" file_is "$SCEN/drivers/nvidia/bind" "0000:01:00.0"
  check perf-unbound "daemon stays off" daemon_inactive
  check perf-unbound "state failed explains the bind" bash -c "grep -q '^state=failed$' '$SCEN/state.txt' && grep -q 'not bound to nvidia' '$SCEN/state.txt'"

  echo "== performance: unbound, modules missing, load binds it (folded in) =="
  prepare perf-load
  rm -f "$SCEN/device/driver"
  printf 'i915 1 0\n' > "$SCEN/stubstate/modules"
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply performance
  check perf-load "rc 0" rc_is 0
  check perf-load "modprobe nvidia called" contains "$SCEN/stub.log" "modprobe nvidia"
  check perf-load "daemon still on" daemon_active

  echo "== powersave: unbinds nvidia driver and verifies nvidia-smi sees no device =="
  prepare powersave-unbind
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply powersave
  check powersave-unbind "rc 0" rc_is 0
  check powersave-unbind "unbind got the PCI id, driver link gone" bash -c "[ \"\$(cat '$SCEN/drivers/nvidia/unbind')\" = '0000:01:00.0' ] && [ ! -L '$SCEN/device/driver' ]"
  check powersave-unbind "daemon still on, cpu reset called" bash -c "[ -f '$SCEN/stubstate/daemon_active' ] && grep -q 'auto-cpufreq --force reset' '$SCEN/stub.log'"
  check powersave-unbind "no remove or rescan write" no_remove_write
  check powersave-unbind "state success records unbound driver" bash -c "grep -q '^state=success$' '$SCEN/state.txt' && grep -q '^driver=none$' '$SCEN/state.txt' && grep -q '^nvidia_smi=fail$' '$SCEN/state.txt'"

  echo "== powersave: refuses unchanged while another holder holds the card =="
  prepare powersave-refuse
  setsid bash -c 'sleep 60 & printf %s "$!" >"$1"' _ "$SCEN/ollama.pid" > /dev/null 2>&1
  holder_pid=$(cat "$SCEN/ollama.pid")
  mkdir -p "$SCEN/proc/$holder_pid/fd"
  printf 'ollama\n' > "$SCEN/proc/$holder_pid/comm"
  ln -sfn /dev/dri/renderD137 "$SCEN/proc/$holder_pid/fd/3"
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply powersave
  check powersave-refuse "rc nonzero, holder named in state" bash -c "[ \"\$(cat '$SCEN/rc')\" = 1 ] && grep -q '$holder_pid:ollama' '$SCEN/state.txt'"
  check powersave-refuse "nothing else touched" bash -c "[ ! -s '$SCEN/drivers/nvidia/unbind' ] && [ \"\$(cat '$SCEN/device/power/control')\" = on ] && ! grep -q 'auto-cpufreq ' '$SCEN/stub.log'"
  check powersave-refuse "daemon still on, holder alive" bash -c "[ -f '$SCEN/stubstate/daemon_active' ] && kill -0 $holder_pid 2>/dev/null"
  kill "$holder_pid" 2> /dev/null || true

  echo "== powersave: kills the known RDD holder and waits for exit =="
  prepare powersave-rdd
  setsid bash -c 'sleep 60 & printf %s "$!" >"$1"' _ "$SCEN/rdd.pid" > /dev/null 2>&1
  rdd_pid=$(cat "$SCEN/rdd.pid")
  mkdir -p "$SCEN/proc/$rdd_pid/fd"
  printf 'RDD Process\n' > "$SCEN/proc/$rdd_pid/comm"
  ln -sfn /dev/dri/renderD137 "$SCEN/proc/$rdd_pid/fd/3"
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply powersave
  check powersave-rdd "rc 0, holder dead, driver unbound" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && ! kill -0 $rdd_pid 2>/dev/null && [ ! -L '$SCEN/device/driver' ]"
  check powersave-rdd "state success, daemon still on" bash -c "grep -q '^state=success$' '$SCEN/state.txt' && [ -f '$SCEN/stubstate/daemon_active' ]"
  kill "$rdd_pid" 2> /dev/null || true

  echo "== powersave: unstuck unbind fails degraded, never claims success =="
  for variant in busy stuck; do
    prepare "unstuck-$variant"
    : > "$SCEN/stubstate/daemon_active"
    if [ "$variant" = busy ]; then
      : > "$SCEN/stubstate/busy_unbind"
      detail="refused or timed out"
    else
      : > "$SCEN/stubstate/unbind_no_effect"
      detail="driver link stayed on nvidia"
    fi
    run_scen apply powersave
    check "unstuck-$variant" "rc nonzero, driver link still present" bash -c "[ \"\$(cat '$SCEN/rc')\" = 1 ] && [ -L '$SCEN/device/driver' ]"
    check "unstuck-$variant" "state failed with the refusal detail, no success record" bash -c "grep -q '^state=failed$' '$SCEN/state.txt' && grep -q '$detail' '$SCEN/state.txt' && ! grep -q '^state=success$' '$SCEN/state.txt'"
    check "unstuck-$variant" "daemon still on" daemon_active
  done

  echo "== powersave unbind then performance rebind through the bind path =="
  prepare powersave-rebind
  run_scen apply powersave
  check powersave-rebind "powersave rc 0, driver unbound" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && [ ! -L '$SCEN/device/driver' ]"
  : > "$SCEN/stubstate/bind_auto"
  run_scen apply performance
  check powersave-rebind "performance rc 0, driver bound again" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && [ -L '$SCEN/device/driver' ] && [ \"\$(cat '$SCEN/drivers/nvidia/bind')\" = '0000:01:00.0' ]"
  check powersave-rebind "state success driver nvidia, no modprobe, no remove" bash -c "grep -q '^state=success$' '$SCEN/state.txt' && grep -q '^driver=nvidia$' '$SCEN/state.txt' && ! grep -q 'modprobe ' '$SCEN/stub.log' && [ ! -s '$SCEN/device/remove' ] && [ ! -s '$SCEN/rescan' ]"

  echo "== starter: queues with --no-block, writes starting first (folded in) =="
  prepare starter-start
  run_scen start performance
  check starter-start "rc 0, unit applied to success" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && grep -q '^state=success$' '$SCEN/state.txt'"
  check starter-start "systemctl called with --no-block" contains "$SCEN/stub.log" "systemctl start --no-block power-mode@performance.service"
  check starter-start "state before unit was starting with mode" bash -c "grep -q '^state=starting$' '$SCEN/stubstate/state_at_start' && grep -q '^mode=performance$' '$SCEN/stubstate/state_at_start'"

  echo "== starter: refused queue writes failed status with mode =="
  prepare starter-fail
  : > "$SCEN/stubstate/fail_start"
  run_scen start powersave
  check starter-fail "rc nonzero, state failed with mode preserved" bash -c "[ \"\$(cat '$SCEN/rc')\" = 1 ] && grep -q '^state=failed$' '$SCEN/state.txt' && grep -q '^mode=powersave$' '$SCEN/state.txt'"
  check starter-fail "step names the queue failure and systemctl exit" bash -c "grep -q 'could not queue' '$SCEN/state.txt' && grep -q 'exited 1' '$SCEN/state.txt'"
  check starter-fail "apply never ran" not_contains "$SCEN/stub.log" "systemd-start"

  echo "== hanging auto-cpufreq: degraded, nonzero, daemon left as seeded =="
  prepare perf-hang
  : > "$SCEN/stubstate/hang_cpu"
  : > "$SCEN/stubstate/daemon_active"
  run_scen apply performance
  check perf-hang "rc nonzero, state failed" bash -c "[ \"\$(cat '$SCEN/rc')\" = 1 ] && grep -q '^state=failed$' '$SCEN/state.txt'"
  check perf-hang "daemon left as seeded" daemon_active
  check perf-hang "no remove or rescan write" no_remove_write

  echo "== concurrent presses through the starter: one switch at a time =="
  prepare concurrent
  printf 'auto\n' > "$SCEN/device/power/control"
  : > "$SCEN/stubstate/bind_auto"
  : > "$SCEN/stubstate/daemon_active"
  STUB_CPU_SLEEP=2 run_scen concurrent
  check concurrent "both presses rc 0" bash -c "[ \"\$(cat '$SCEN/rc1')\" = 0 ] && [ \"\$(cat '$SCEN/rc2')\" = 0 ]"
  check concurrent "auto-cpufreq never ran twice at once" file_is "$SCEN/stubstate/cpu.max" "1"
  check concurrent "both units started through systemctl" bash -c "grep -q 'systemd-start performance' '$SCEN/stub.log' && grep -q 'systemd-start powersave' '$SCEN/stub.log' && [ ! -s '$SCEN/device/remove' ] && [ ! -s '$SCEN/rescan' ]"

  echo "== screenpad: off writes blanked, on writes lit =="
  prepare screenpad-toggle
  mkdir -p "$SCEN/backlight/asus_fake"
  printf '0\n' > "$SCEN/backlight/asus_fake/bl_power"
  run_scen screenpad off
  check screenpad-toggle "off rc 0, bl_power reads 4" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && [ \"\$(cat '$SCEN/backlight/asus_fake/bl_power')\" = 4 ]"
  run_scen screenpad on
  check screenpad-toggle "on rc 0, bl_power reads 0" bash -c "[ \"\$(cat '$SCEN/rc')\" = 0 ] && [ \"\$(cat '$SCEN/backlight/asus_fake/bl_power')\" = 0 ]"

  echo "== screenpad write lands but never settles =="
  prepare screenpad-no-settle
  mkdir -p "$SCEN/backlight/asus_fake"
  printf '0\n' > "$SCEN/backlight/asus_fake/bl_power"
  : > "$SCEN/stubstate/no_settle_bl_power"
  run_scen screenpad off
  check screenpad-no-settle "rc nonzero, bl_power unchanged" bash -c "[ \"\$(cat '$SCEN/rc')\" = 1 ] && [ \"\$(cat '$SCEN/backlight/asus_fake/bl_power')\" = 0 ]"
  check screenpad-no-settle "error names the unsettled value" contains "$SCEN/script.err" "did not settle bl_power to 4"

else
  echo "SKIP namespace scenarios: unshare -rm not permitted here, so they only run locally; the contract checks below still run"
fi

echo "== screenpad contract in the nix declaration =="
# The bash scenarios inject the encodings, so they prove power.sh's mapping but
# not the values it is handed; these pin the declaration and its baking.
check unit "contract keeps 0 lit" grep -q 'lit = 0;' "$SCRIPT_DIR/../screenpad/default.nix"
check unit "contract keeps 4 blanked" grep -q 'blanked = 4;' "$SCRIPT_DIR/../screenpad/default.nix"
check unit "root copy takes lit from the contract" grep -q 'SCREENPAD_LIT=${toString screenpad.lit}' "$SCRIPT_DIR/../power.nix"
check unit "root copy takes blanked from the contract" grep -q 'SCREENPAD_BLANKED=${toString screenpad.blanked}' "$SCRIPT_DIR/../power.nix"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
