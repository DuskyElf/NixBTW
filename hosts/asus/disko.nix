# Not wired in: no `disko` key in default.nix, because this machine is already
# installed and nothing here should ever format it. Reinstall only: pass the
# key temporarily, install, drop it. Layout rationale: ADR 0012.
let
  disk = import ./disk.nix;
  f2fsArgs = [
    "-O"
    "extra_attr,compression"
  ];
  f2fsMountOptions = [
    "noatime"
    "compress_algorithm=zstd:3"
    "compress_mode=fs"
  ];
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = disk.device;

    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1G";
          type = "EF00";
          label = disk.labels.boot;
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            extraArgs = [
              "-n"
              disk.labels.boot
            ];
            mountOptions = [
              "fmask=0077"
              "dmask=0077"
            ];
          };
        };

        nixos = {
          size = "200G";
          label = disk.labels.root;
          content = {
            type = "filesystem";
            format = "f2fs";
            mountpoint = "/";
            extraArgs = f2fsArgs ++ [
              "-l"
              disk.labels.root
            ];
            mountOptions = f2fsMountOptions;
          };
        };

        home = {
          size = "100%";
          label = disk.labels.home;
          content = {
            type = "filesystem";
            format = "f2fs";
            mountpoint = "/home";
            extraArgs = f2fsArgs ++ [
              "-l"
              disk.labels.home
            ];
            mountOptions = f2fsMountOptions;
          };
        };
      };
    };
  };
}
