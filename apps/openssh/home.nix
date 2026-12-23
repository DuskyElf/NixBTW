# The client half of OpenSSH: this machine's ~/.ssh/config. Each entry in
# hostConfig.ssh.aliases becomes a Host block, so a short name stands in for the
# address on the command line.
#
# The file belongs to the switch: an editor that saves over it replaces the copy
# below, and the next switch then refuses to clobber it. Add a block through
# ssh.aliases instead.
#
# The activation step copies the store link to a real file with mode 600:
# ssh refuses a config owned by neither the user nor root, and store files
# are owned by the build user, so a plain link fails every ssh invocation
# on this host. Upstream issue nix-community/home-manager#322, open since
# 2018. The force on the file entry lets the next switch re-link over the
# copy so the step can refresh it.
#
# There is no server half. No host in this repo runs sshd.
{
  hostConfig,
  lib,
  ...
}:
{
  programs.ssh = {
    enable = true;
    # True would warn on every switch that the module's default values will be
    # removed. Dropping them changes nothing except that ssh reads
    # ~/.ssh/known_hosts2 again, and no such file exists.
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
