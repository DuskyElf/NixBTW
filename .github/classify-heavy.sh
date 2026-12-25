#!/usr/bin/env bash
# Is this build log a real compilation?
#
#   classify-heavy.sh <build-log>
#
# Exit 0 means the builder ran a compiler (C/C++, Rust, Go, CMake/make, bun,
# pnpm, javac), so the path is worth publishing to the signed cache. Exit 1
# means it only downloaded, unpacked, patched, wrapped, patchelfed or
# generated config. Exit 2 is usage or a missing log.
#
# The boundary is a compiler invocation in command position, not a compiler
# path mentioned in passing. `export CC=/nix/store/.../bin/gcc` configures a
# build; it does not compile. A log line starting (after a `+` trace prefix or
# a shell separator) with a compiler command is the evidence that counts.
set -euo pipefail

log=${1:?usage: classify-heavy.sh <build-log>}
[ -f "$log" ] || { echo "no build log at $log" >&2; exit 2; }

# One anchored alternative per toolchain family. The token before the command
# name allows a store path prefix (/nix/store/.../bin/gcc) but no `=`, quote
# or other punctuation, so assignments and quoted strings do not match.
pattern='(^|[[:space:];|&])(\+ +)?[A-Za-z0-9_./-]*((gcc|g\+\+|clang|clang\+\+|cc|c\+\+|rustc|javac)([[:space:]]|$)|cargo[[:space:]]+(build|rustc)|go[[:space:]]+build|cmake[[:space:]].*(--build|^[[:space:]]*-B)|make([[:space:]]|$)|bun[[:space:]]+(build|run)|pnpm[[:space:]]+(install|build|run))'

if grep -Eq "$pattern" "$log"; then
  exit 0
fi
exit 1
