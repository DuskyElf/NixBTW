# Split the tree by role, with host identity as data

The tree is split by what a file is: `lib/` is plumbing (nixpkgs instances, the jail wrapper, the kernel call, and `mkHost`), `base/` is machine-wide configuration, `apps/` is one app per file or directory, `nix/entry.nix` and `flake.nix` only wire outputs, and `hosts/<name>/` is one machine. Machine and user specifics are data in `hosts/<name>/config.nix`, evaluated once against the schema in `lib/host.nix` and passed to both configurations as `hostConfig`, so `base/` and `apps/` never hardcode a username, connector, or device path, and a host with no such hardware simply lacks the values. The earlier cli/gui split was dropped because it named whether an app has a window while the boundary that decides a rebuild is home-manager versus NixOS, and usernames, `wayland-1`, the screenpad connector, and `BAT0` had each been restated across app modules.

## Consequences

- A new machine is a `hosts/<name>/` directory and nothing else, and `hosts/` is discovered rather than listed.
- Taste (colours, keybinds) stays in the module that uses it. Only values another module reads become host data.
- Checking a shared-module change against asus is still required, because asus is the only host this tree installs today.
