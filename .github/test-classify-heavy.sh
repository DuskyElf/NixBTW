#!/usr/bin/env bash
# Real compilations exit 0, everything else exit 1, a missing log exit 2.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fail=0
check() { # <name> <want 0|1>, fixture log on stdin
  cat > "$scratch/block"
  if "$here/classify-heavy.sh" "$scratch/block"; then got=0; else got=$?; fi
  if [ "$got" = "$2" ]; then echo "ok   $1"; else
    echo "FAIL $1: exit $got, wanted $2"
    fail=1
  fi
}

check rust-compiles 0 << 'EOF'
+ /nix/store/aaa-cargo-1.90/bin/cargo build --release
   Compiling voxtype v1.3.2
+ /nix/store/bbb-rustc/bin/rustc --crate-name voxtype src/main.rs
EOF

check c-compile 0 << 'EOF'
+ /nix/store/ccc-gcc-wrapper-14/bin/gcc -O2 -c hello.c -o hello.o
EOF

check kernel-module-cc 0 << 'EOF'
+ make -j 16 bzImage modules
  CC [M]  /build/source/drivers/gpu/nv.o
  LD [M]  /build/source/drivers/gpu/nvidia.o
EOF

check untraced-rust-compiling 0 << 'EOF'
cargoBuildHook flags: --release
   Compiling voxtype v1.3.2 (/nix/store/src/voxtype)
    Finished release [optimized] target(s) in 4m 2s
EOF

check download-and-wrap 1 << 'EOF'
+ curl -fLo app.AppImage https://example.invalid/app
installing app
+ wrapProgram /nix/store/ddd/bin/app --prefix PATH : /nix/store/eee-coreutils/bin
EOF

check patchelf-only 1 << 'EOF'
+ patchelf --set-interpreter /nix/store/fff-libc/lib/ld.so /nix/store/ggg/bin/app
+ strip /nix/store/ggg/bin/app
EOF

check compiler-in-prose 1 << 'EOF'
echo gcc will be used by the next step
not running gcc today
EOF

if "$here/classify-heavy.sh" "$scratch/nope" 2> /dev/null; then got=0; else got=$?; fi
[ "$got" = 2 ] && echo "ok   missing file" || {
  echo "FAIL missing file: exit $got"
  fail=1
}

exit "$fail"
