#!/usr/bin/env bash
# The pre-push hook gates this checkout only, caches a clean passed HEAD, and
# leaves dirty trees or failing checks uncached.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/.." && pwd)
hook=$repo/apps/git/pre-push.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1"
  fail=1
}

bin=$work/bin
log=$work/nix-shell.log
mkdir -p "$bin"
cat > "$bin/nix-shell" << 'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$NIX_SHELL_LOG"
exit "${NIX_SHELL_RC:-0}"
STUB
chmod +x "$bin/nix-shell"
: > "$log"

make_repo() { # <dir>
  mkdir -p "$1/apps/git"
  cp "$hook" "$1/apps/git/pre-push.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$1/check.sh"
  chmod +x "$1/apps/git/pre-push.sh" "$1/check.sh"
  git -C "$1" init -q
  git -C "$1" config user.name Test
  git -C "$1" config user.email test@example.com
  printf 'one\n' > "$1/file"
  git -C "$1" add apps check.sh file
  git -C "$1" -c commit.gpgsign=false commit -qm init
}

run_hook() { # <dir> <hook> <input>
  (
    cd "$1"
    PATH="$bin:$PATH" NIX_SHELL_LOG="$log" NIX_SHELL_RC="${NIX_SHELL_RC:-0}" \
      bash "$2"
  ) <<< "$3"
}

zero=0000000000000000000000000000000000000000
tree=$work/tree
make_repo "$tree"
oid=$(git -C "$tree" rev-parse HEAD)
refs="refs/heads/main $oid refs/heads/main $zero"

other=$work/other
make_repo "$other"
run_hook "$other" "$hook" "$refs" > /dev/null
[ ! -s "$log" ] && ok "other repository does not run the dots check" ||
  bad "hook ran outside the dots checkout"

tree_hook=$tree/apps/git/pre-push.sh
run_hook "$tree" "$tree_hook" "$refs" > /dev/null
[ "$(wc -l < "$log")" = 1 ] && grep -qx -- '--run ./check.sh' "$log" &&
  ok "clean push of HEAD runs check.sh once" ||
  bad "clean push did not run check.sh once: $(cat "$log")"

run_hook "$tree" "$tree_hook" "$refs" > /dev/null
[ "$(wc -l < "$log")" = 1 ] && [ "$(cat "$tree/.git/check-passed")" = "$oid" ] &&
  ok "a passed HEAD skips the check on a repeat push" ||
  bad "cache did not skip a passed HEAD"

printf 'two\n' > "$tree/file"
run_hook "$tree" "$tree_hook" "$refs" > /dev/null
[ "$(wc -l < "$log")" = 2 ] && ok "dirty checkout reruns the check" ||
  bad "dirty checkout reused the cache"
git -C "$tree" checkout -q -- file

rm -f "$tree/.git/check-passed"
if NIX_SHELL_RC=1 run_hook "$tree" "$tree_hook" "$refs" > /dev/null 2>&1; then
  bad "failing check still allowed the push"
else
  [ ! -e "$tree/.git/check-passed" ] && ok "failing check blocks push and is not cached" ||
    bad "failing check wrote the cache"
fi

before=$(wc -l < "$log")
run_hook "$tree" "$tree_hook" "refs/heads/main $zero refs/heads/main $oid" > /dev/null
[ "$(wc -l < "$log")" = "$before" ] && ok "ref deletion does not run the check" ||
  bad "ref deletion ran the check"

exit "$fail"
