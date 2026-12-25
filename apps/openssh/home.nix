# ~/.ssh/config from hostConfig.ssh.aliases; no sshd anywhere in this repo.
# The 600 copy below exists because ssh refuses a config owned by neither
# user nor root, and store files are builder-owned (home-manager#322).
{
  hostConfig,
  lib,
  ...
}:
{
  programs.ssh = {
    enable = true;
    # False: avoids deprecation warnings; the dropped defaults change nothing.
    enableDefaultConfig = false;
    settings = lib.mapAttrs (_: hostName: { HostName = hostName; }) hostConfig.ssh.aliases;
  };

  home.file.".ssh/config".force = true;

  home.activation.fixSshPermissions = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run install -d -m 0700 "$HOME/.ssh"
    if [ -L "$HOME/.ssh/config" ]; then
      src="$(readlink -f "$HOME/.ssh/config")"
      run rm -f "$HOME/.ssh/config"
      run install -m 0600 "$src" "$HOME/.ssh/config"
    fi
  '';
}
