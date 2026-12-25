#!/usr/bin/env bash
# Fixture logs for classify-heavy.sh: a Rust compile and a Go build publish;
# a download-and-wrap, a patchelf-only build and generated config do not.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fail=0
check() { # <name> <want 0|1>, fixture log on stdin
  cat >"$scratch/block"
  if "$here/classify-heavy.sh" "$scratch/block"; then got=0; else got=$?; fi
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: exit $got, wanted $2"; fail=1; fi
}

check rust-compiles 0 <<'EOF'
+ /nix/store/aaa-cargo-1.90/bin/cargo build --release
   Compiling voxtype v1.3.2
+ /nix/store/bbb-rustc/bin/rustc --crate-name voxtype src/main.rs
EOF

check go-build 0 <<'EOF'
+ go build -o result ./cmd/app
EOF

check c-compile 0 <<'EOF'
+ /nix/store/ccc-gcc-wrapper-14/bin/gcc -O2 -c hello.c -o hello.o
EOF

check kernel-make 0 <<'EOF'
+ make -j 16 bzImage modules
  CC      init/main.o
EOF

check kernel-module-cc 0 <<'EOF'
+ make -j 16 bzImage modules
  CC [M]  /build/source/drivers/gpu/nv.o
  LD [M]  /build/source/drivers/gpu/nvidia.o
EOF

check download-and-wrap 1 <<'EOF'
+ curl -fLo app.AppImage https://example.invalid/app
installing app
+ wrapProgram /nix/store/ddd/bin/app --prefix PATH : /nix/store/eee-coreutils/bin
EOF

check patchelf-only 1 <<'EOF'
+ patchelf --set-interpreter /nix/store/fff-libc/lib/ld.so /nix/store/ggg/bin/app
+ strip /nix/store/ggg/bin/app
EOF

check generated-config 1 <<'EOF'
export CC=/nix/store/hhh-gcc-wrapper-14/bin/gcc
export CFLAGS="-march=x86-64-v3"
@subst@ replaced in config.ini
EOF

check untraced-rust-compiling 0 <<'EOF'
cargoBuildHook flags: --release
   Compiling voxtype v1.3.2 (/nix/store/src/voxtype)
    Finished release [optimized] target(s) in 4m 2s
EOF

check make-install-only 1 <<'EOF'
+ make install DESTDIR=/nix/store/out
cp -r build/lib /nix/store/out/lib
EOF

check pnpm-install-only 1 <<'EOF'
+ pnpm install --frozen-lockfile
Progress: resolved 412, downloaded 412, added 412
EOF

check compiler-in-prose 1 <<'EOF'
echo gcc will be used by the next step
not running gcc today
EOF

check bun-build 0 <<'EOF'
+ bun build src/index.ts --outdir dist
EOF

check empty-log 1 <<'EOF'
EOF
rm -f "$scratch/block"
# ^ The empty-block case above wrote an empty file; a missing file is exit 2.
if "$here/classify-heavy.sh" "$scratch/nope" 2>/dev/null; then got=0; else got=$?; fi
[ "$got" = 2 ] && echo "ok   missing file" || { echo "FAIL missing file: exit $got"; fail=1; }

exit "$fail"
