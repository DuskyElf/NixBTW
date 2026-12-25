# Bash opt-in (no zsh setup). `nx` is duplicated in apps/zsh.nix; keep identical.
{
  programs.bash = {
    enable = true;
    initExtra = ''
      PS1='\u@\h:\w\$ '
      shopt -s histappend checkwinsize

      nx() {
        nix-shell -p "$1" --run "$1"
      }
    '';
  };
}
