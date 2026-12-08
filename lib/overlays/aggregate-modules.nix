# The stable aggregator expects every kernel to carry modules.cer: it was
# written when nixpkgs signed each module with kmodigest and concatenated the
# per-module certs. The kernel-update rev builds with MODULE_SIG=no now, so its
# modules output has no .cer files and no modules.cer, and the system's
# modulesTree (pkgs.aggregateModules over the kernel-update kernel) fails with
# "cannot stat .../modules.cer" on both hosts.
#
# This keeps the old merge when the file exists and skips it when it does not,
# so an old signed kernel and a new unsigned one both aggregate. One place,
# both hosts, and it stops mattering which side updates first.
_final: prev: {
  aggregateModules =
    modules:
    prev.buildEnv {
      name = "kernel-modules";

      paths = modules;

      pathsToLink = [
        "/lib/modules"
        "/etc/depmod.d"
      ];

      postBuild = ''
        source ${prev.stdenvNoCC}/setup

        if ! test -d "$out/lib/modules"; then
          echo "No modules found."
          exit 0
        fi

        kernelVersion=$(cd $out/lib/modules && ls -d *)
        if test "$(echo $kernelVersion | wc -w)" != 1; then
           echo "inconsistent kernel versions: $kernelVersion"
           exit 1
        fi

        echo "kernel version is $kernelVersion"

        shopt -s extglob

        if test -w $out/lib/modules/$kernelVersion; then
            rm -f $out/lib/modules/$kernelVersion/modules.!(builtin*|order*|cer)
            ${prev.kmod}/bin/depmod -b $out -C $out/etc/depmod.d -a $kernelVersion
            if test -f $out/lib/modules/$kernelVersion/modules.cer; then
              cd -- "$out/lib/modules/$kernelVersion"
              cp --no-preserve=mode,ownership --remove-destination \
                -- "$(readlink -f modules.cer)" modules.cer
              sed "1,$(wc -l < modules.order)d; s/\.ko.*/.ko.cer/" modules.dep \
                  | xargs -d'\n' cat >> modules.cer
            fi
        fi
      '';
    };
}
