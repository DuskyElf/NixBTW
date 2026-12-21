{
  pkgs,
  ...
}:
{
  home.packages = with pkgs; [
    # Designer bot tooling calls ffmpeg and ffprobe by name (cook
    # side-by-side renders, cinetic film tools, extract-taste video
    # mode), and the jail guest PATH is only the profile bin dirs, so
    # ffmpeg belongs in the user profile beside nodejs and bubblewrap.
    # ffmpeg-full carries libx264, which cinetic renders want.
    ffmpeg-full
  ];
}
