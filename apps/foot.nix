# foot renders on the CPU into wl_shm, so redraws never reach niri's render
# engine (kitty's eased blink repainted the whole 4K surface). No tabs/splits;
# tmux covers both. Stylix supplies font/colors.
{ ... }:
{
  programs.foot = {
    enable = true;
    settings = {
      cursor.blink = "yes"; # kitty blinked at 0.5 s, same rate
      scrollback.lines = "2000"; # kitty's default; foot's is 1000
    };
  };
}
