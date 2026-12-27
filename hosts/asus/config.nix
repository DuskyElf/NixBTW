# Identity as data (schema lib/host.nix); driver/kernel work stays in system.nix.
{
  hostName = "asus";
  timeZone = "Asia/Kolkata";

  stateVersion = {
    system = "25.11";
    home = "25.11";
  };

  locale = {
    default = "en_US.UTF-8";
    # Indian regional formats, English strings.
    extra = "en_IN";
  };

  user = {
    name = "duskyelf";
    home = "/home/duskyelf";
    description = "DuskyElf";
    shell = "zsh";
    git = {
      name = "DuskyElf";
      email = "duskyelf.dev+git@gmail.com";
      signingKey = "~/.ssh/id_ed25519_signing";
    };
  };

  # t3code serves on 3773 via tailscale serve, so this account operates it.
  tailscale.operator = true;

  # CI moves these pins and commits the lock; the laptop only applies it.
  # Unlisted pins keep their rev, except nixpkgs-kernel-update (forward-only).
  dailyUpdate = {
    # Daily run skips switches until the cache serves this kernel.
    kernelCache = (builtins.fromJSON (builtins.readFile ../../lib/kernel-cache.json)).url;
    devshells = true;
    graphicalSession = true;
    cores = 16;
    # Kernel pin listed so CI moves it forward-only.
    pins = [
      "nixpkgs-stable"
      "nixpkgs-unstable-small-daily"
      "zen-browser"
      "nixpkgs-kernel-update"
      "llm-agents"
    ];
  };

  # y=864 is the primary's logical height (1440/(5/3)); move scale and it together.
  # 1440p at scale 5/3 keeps the logical size at 1536x864, so the screenpad
  # position below stays correct; only sharpness is traded for pixels.
  niri = {
    outputs = {
      "eDP-1" = {
        focus-at-startup = true;
        mode = {
          width = 2560;
          height = 1440;
          refresh = 60.0;
          # Not offered by the panel; apps/niri/settings.nix turns this into
          # `mode custom=true` in the generated config (the niri module
          # cannot emit that flag itself).
          custom = true;
        };
        position = {
          x = 0;
          y = 0;
        };
        scale = 5.0 / 3.0;
      };

      "DP-2" = {
        # Screenpad: geometry only; apps/screenpad forces it unmapped.
        # Native only: at 2560x733 the panel showed the left part of the
        # frame repeated down its height, with both niri's auto timings
        # and the native timings scaled by 2/3. Live-tested 2026-12-27:
        # 3840x1100 at scale 2.5 fills it correctly at the same logical
        # 1536x440. Do not flag this mode custom. The refresh is the
        # panel's other offered rate (preferred is 60.017); the toggle
        # applies it as a plain mode on power-on.
        mode = {
          width = 3840;
          height = 1100;
          refresh = 48.018;
        };
        position = {
          x = 0;
          y = 864;
        };
        scale = 2.5;
      };
    };

    # i915 rejects modifiers; niri fails to modeset without this.
    env.WLR_DRM_NO_MODIFIERS = "1";

    # iGPU only: powersave unbinds nvidia, whose absence is not an error.
    render = {
      primary = "/dev/dri/by-path/pci-0000:00:02.0-render";
      ignore = "/dev/dri/by-path/pci-0000:01:00.0-render";
    };
  };

  hardware = {
    backlight = "intel_backlight";

    screenpad = {
      output = "DP-2";
      device = "asus_screenpad";
    };

    battery = {
      device = "BAT0";
      chargeLimit = 80;
    };

    # RTX 2060 6GB: 16k context is what fits.
    gpu = {
      pciPath = "/sys/bus/pci/devices/0000:01:00.0";
    };
  };
}
