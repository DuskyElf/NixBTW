# shellcheck shell=bash
# The screenpad switch, sourced into a writeShellApplication by
# apps/screenpad/default.nix, which injects every value below: the output, the
# device, the backlight path, the scale, plain and custom modes and position, the lit and blanked
# encodings, and the root power helper. Do not spell a number or build the sysfs path here.
#
# The root helper is the store copy at /usr/local/sbin/power.sh, so a change
# that spans both halves needs the system switch before the home one;
# otherwise this calls the old script with the new arguments.
#
# niri isn't a runtimeInput: the session gets the compositor from
# programs.niri.enable in apps/niri/system.nix (package from nixpkgs-stable via
# apps/niri/settings.nix), so PATH resolves the binary actually running.
# Pinning it here would duplicate that package reference for no reason, while
# PATH already has the running compositor. sudo is not a runtimeInput either:
# the store sudo is not setuid and sits ahead of /run/wrappers/bin, so it fails
# with "effective uid is not 0". Keep inheritPath at its default.
output=$SCREENPAD_OUTPUT
device=$SCREENPAD_DEVICE
scale=$SCREENPAD_SCALE
custom_mode=$SCREENPAD_CUSTOM_MODE
mode=$SCREENPAD_MODE
pos_x=$SCREENPAD_POS_X
pos_y=$SCREENPAD_POS_Y
power=$POWER_SCRIPT
bl_power=$SCREENPAD_BL_POWER
lit=$SCREENPAD_LIT
blanked=$SCREENPAD_BLANKED

# A second press is dropped, not queued: a held key would otherwise stack
# toggles and leave the panel in a random state. The bind also sets
# repeat = false.
exec 9> "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/screenpad-toggle.lock"
flock -n 9 || exit 0

if ! command -v niri > /dev/null; then
  notify-send "Secondary Display" "niri is not on PATH" -t 2000 || true
  exit 1
fi
# A binary is not a compositor: without a session this would light the panel
# and then time out, so refuse before touching the hardware.
if ! niri msg version > /dev/null 2>&1; then
  notify-send "Secondary Display" "niri is not running" -t 2000 || true
  exit 1
fi
if [ ! -r "$bl_power" ]; then
  notify-send "Secondary Display" "No backlight device $device" -t 2000 || true
  exit 1
fi

# niri prints a known but unmapped output without a current mode.
mapped() {
  niri msg outputs 2> /dev/null | awk -v tag="($output)" '
    /^Output / { active = index($0, tag) > 0; next }
    active && /Current mode/ { found = 1 }
    END { exit !found }
  '
}

# Write the hardware and read back the driver's cached value. The exit code
# alone is not enough: a power.sh from before the value swap accepts
# `screenpad on|off` and writes the opposite value (its `off` writes 0, which
# lights the panel). sudo -n fails at once instead of prompting inside a
# keybind-spawned process.
power_state() {
  local want
  case "$1" in
    off) want=$blanked ;;
    on) want=$lit ;;
  esac
  if ! sudo -n "$power" screenpad "$1"; then
    notify-send "Secondary Display" "power.sh screenpad $1 failed" -t 2000 || true
    return 1
  fi
  if [ "$(cat "$bl_power" 2> /dev/null)" != "$want" ]; then
    notify-send "Secondary Display" "power.sh did not change bl_power" -t 2000 || true
    return 1
  fi
}

power_on() {
  # Enable the output before powering the panel: when the DP hotplug arrives,
  # niri's scan then sees it enabled and maps it. The loop covers the modeset
  # losing its race with link training (EINVAL); every `output on` re-runs that
  # scan. Half-second spacing: link training takes several seconds here, and a
  # faster recreate-and-test-commit loop hammers a marginal link.
  niri msg output "$output" on > /dev/null 2>&1 || true
  if ! power_state on; then
    niri msg output "$output" off > /dev/null 2>&1 || true
    return 1
  fi
  for _ in {1..20}; do
    niri msg output "$output" on > /dev/null 2>&1 || true
    sleep 0.5
    if mapped; then
      # The config carries only `off` for this output, so its configured
      # geometry never reaches niri; apply it now that the panel is mapped.
      # A requested mode comes first (custom if stated, else plain); if
      # the panel rejects it, keep the mapped mode and rescale so the
      # logical width (thus alignment) is unchanged.
      requested_mode=$custom_mode
      requested_kind=custom-mode
      if [ -z "$requested_mode" ]; then
        requested_mode=$mode
        requested_kind=mode
      fi
      if [ -n "$requested_mode" ]; then
        niri msg output "$output" "$requested_kind" "$requested_mode" > /dev/null 2>&1 || true
        mode_w=${requested_mode%%x*}
        current_w=$(niri msg outputs 2> /dev/null | awk -v tag="($output)" '
          /^Output / { active = index($0, tag) > 0; next }
          active && /Current mode:/ { split($3, parts, "x"); print parts[1]; exit }
        ')
        if [ -n "$current_w" ] && [ "$current_w" != "$mode_w" ]; then
          scale=$(awk -v s="$scale" -v w="$current_w" -v mw="$mode_w" 'BEGIN { printf "%.10g", s * w / mw }')
        fi
      fi
      niri msg output "$output" scale "$scale" > /dev/null 2>&1 || true
      niri msg output "$output" position set "$pos_x" "$pos_y" > /dev/null 2>&1 || true
      notify-send "Secondary Display" "Turned ON" -t 1000 || true
      return 0
    fi
  done
  # Never leave a lit panel with no output behind: blank it and say what
  # actually happened, so the next press is a clean off to on cycle.
  if power_state off; then
    niri msg output "$output" off > /dev/null 2>&1 || true
    notify-send "Secondary Display" "niri did not attach $output; panel blanked" -t 2000 || true
  else
    niri msg output "$output" off > /dev/null 2>&1 || true
    notify-send "Secondary Display" "niri did not attach $output; panel still lit" -t 2000 || true
  fi
  return 1
}

power_off() {
  # Blank first: if the write fails, keep the output mapped instead of leaving
  # a lit panel that shows nothing.
  power_state off || return 1
  niri msg output "$output" off > /dev/null 2>&1 || true
  notify-send "Secondary Display" "Turned OFF" -t 1000 || true
}

case "${1:-toggle}" in
  on) power_on ;;
  off) power_off ;;
  toggle)
    # The blanked value means the panel is dark and the next press turns it on.
    if [ "$(cat "$bl_power" 2> /dev/null)" = "$blanked" ]; then
      power_on
    else
      power_off
    fi
    ;;
  *)
    echo "usage: screenpad-toggle [on|off|toggle]" >&2
    exit 2
    ;;
esac
