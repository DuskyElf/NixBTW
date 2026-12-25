#!/usr/bin/env bash
# Is this build log a real compilation?
#
#   classify-heavy.sh <build-log>
#
# Exit 0 means the builder compiled something, so the path is worth publishing
# to the signed cache. Exit 1 means it only downloaded, unpacked, patched,
# wrapped, patchelfed or generated config. Exit 2 is usage or a missing log.
#
# Evidence, not mentions. A compiler counts only in command position: at the
# start of a line (after optional indentation) or behind a shell trace `+`,
# a `;`, `&&` or `|` separator. `echo gcc` and `not running gcc today` mention
# a compiler; they do not run one. Toolchains that drive without tracing
# (cargoBuildHook runs `cargo build` untraced) leave their own records:
# cargo's `Compiling <crate> v<version>` lines and make's `CC <file>.o`
# compile-action lines. A bare `make install` or `pnpm install` proves
# nothing by itself, so build drivers count only with that evidence beside
# them.
set -euo pipefail

log=${1:?usage: classify-heavy.sh <build-log>}
[ -f "$log" ] || {
  echo "no build log at $log" >&2
  exit 2
}

# Command position: line start (indentation allowed), a `+` trace prefix, or
# after a shell separator. The token allows a store path prefix
# (/nix/store/.../bin/gcc) but no `=` or quote, so assignments such as
# `export CC=/nix/store/.../bin/gcc` configure a build without matching.
cmd='^[[:space:]]*(\+ +)?[A-Za-z0-9_./-]*(gcc|g\+\+|clang|clang\+\+|cc|c\+\+|rustc|javac)([[:space:]]|$)'
sep='(;|&&|\|)[[:space:]]*(\+ +)?[A-Za-z0-9_./-]*(gcc|g\+\+|clang|clang\+\+|cc|c\+\+|rustc|javac)([[:space:]]|$)'
drivers='^[[:space:]]*(\+ +)?[A-Za-z0-9_./-]*((cargo[[:space:]]+(build|rustc)|go[[:space:]]+build|bun[[:space:]]+build|pnpm[[:space:]]+run[[:space:]]+build|cmake[[:space:]].*--build))'
# Untraced records the supported hooks leave behind.
records='^[[:space:]]*(Compiling[[:space:]]+[A-Za-z0-9_-]+[[:space:]]+v[0-9]|(CC|CXX|HOSTCC|HOSTCXX)[[:space:]]+(\[M\][[:space:]]+)?\S+\.(o|c|S|cpp|cc|s|cxx))'

if grep -Eq "$cmd|$sep|$drivers|$records" "$log"; then
  exit 0
fi
exit 1
