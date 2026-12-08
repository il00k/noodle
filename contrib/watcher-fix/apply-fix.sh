#!/usr/bin/env bash
# Build and install the noodle watcher fix (branch fix/watcher-self-write-overflow).
# Never restarts any service; it only prints restart instructions.
set -euo pipefail

FORK_URL="https://github.com/il00k/noodle.git"
BRANCH="fix/watcher-self-write-overflow"
SRC="${NOODLE_SRC:-./noodle-src}"
BIN="${NOODLE_BIN:-}"
REVERT=0

usage() {
  cat <<'USAGE'
Usage: apply-fix.sh [options]

  --src DIR    Where to clone/update the noodle source (default: ./noodle-src, or $NOODLE_SRC)
  --bin PATH   Noodle binary to replace (default: $NOODLE_BIN, else `mise where github:poteto/noodle`, else `command -v noodle`)
  --revert     Restore <bin>.stock over <bin> and exit
  -h, --help   Show this help

Prerequisites: git, Go 1.25, pnpm (for the embedded UI). Linux; macOS untested.
USAGE
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$2"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --src) [ $# -ge 2 ] || die "--src needs a directory"; SRC=$2; shift 2 ;;
    --bin) [ $# -ge 2 ] || die "--bin needs a path"; BIN=$2; shift 2 ;;
    --revert) REVERT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done

resolve_bin() {
  if [ -n "$BIN" ]; then printf '%s\n' "$BIN"; return; fi
  if command -v mise >/dev/null 2>&1; then
    local d
    d=$(mise where github:poteto/noodle 2>/dev/null || true)
    if [ -n "$d" ] && [ -x "$d/noodle" ]; then printf '%s\n' "$d/noodle"; return; fi
  fi
  command -v noodle 2>/dev/null || true
}

BIN=$(resolve_bin)
[ -n "$BIN" ] || die "could not find the noodle binary; pass --bin PATH"
[ -f "$BIN" ] || die "noodle binary not found at: $BIN"

if [ "$REVERT" -eq 1 ]; then
  [ -f "$BIN.stock" ] || die "no backup at $BIN.stock; nothing to revert"
  cp -p "$BIN.stock" "$BIN"
  printf 'restored %s from %s\n' "$BIN" "$BIN.stock"
  sha256sum "$BIN" 2>/dev/null || shasum -a 256 "$BIN"
  printf 'restart your noodle process, e.g. systemctl --user restart <your-noodle-service>\n'
  exit 0
fi

need git "git is required"
command -v go >/dev/null 2>&1 || die "Go 1.25 is required (if you use mise: mise use go@1.25)"
need pnpm "pnpm is required to build the embedded UI"
GO=(go)
gover=$(go env GOVERSION 2>/dev/null || true)
if [ -z "$gover" ] && command -v mise >/dev/null 2>&1 && mise x go@1.25 -- go env GOVERSION >/dev/null 2>&1; then
  GO=(mise x go@1.25 -- go)
  gover=$(mise x go@1.25 -- go env GOVERSION 2>/dev/null || true)
fi
case "$gover" in
  go1.25*) ;;
  *) die "Go 1.25 required, found: ${gover:-unknown}" ;;
esac

if [ -d "$SRC/.git" ]; then
  printf 'updating existing source in %s\n' "$SRC"
  git -C "$SRC" fetch -q origin "$BRANCH"
else
  printf 'cloning %s into %s\n' "$FORK_URL" "$SRC"
  git clone -q "$FORK_URL" "$SRC"
  git -C "$SRC" fetch -q origin "$BRANCH"
fi
git -C "$SRC" checkout -q -B "$BRANCH" "origin/$BRANCH"

if [ ! -d "$SRC/ui/dist/client" ]; then
  printf 'building embedded UI\n'
  ( cd "$SRC" && pnpm --filter noodle-ui install --frozen-lockfile >/dev/null && pnpm --filter noodle-ui build >/dev/null ) || die "UI build failed"
fi

printf 'running go test ./...\n'
( cd "$SRC" && "${GO[@]}" test ./... >/dev/null ) || die "go test failed; not installing"

OUT=$(mktemp -d)/noodle
( cd "$SRC" && "${GO[@]}" build -o "$OUT" . ) || die "go build failed"

if [ -f "$BIN.stock" ]; then
  printf 'keeping existing backup %s\n' "$BIN.stock"
else
  cp -p "$BIN" "$BIN.stock"
  printf 'backed up current binary to %s\n' "$BIN.stock"
fi
cp "$OUT" "$BIN"
chmod 755 "$BIN"
printf 'installed patched noodle at %s\n' "$BIN"
sha256sum "$BIN" 2>/dev/null || shasum -a 256 "$BIN"
cat <<'EOF'

Next: restart your noodle process so it uses the new binary, e.g.
  systemctl --user restart <your-noodle-service>
or stop it and run `noodle start` again by hand.

To undo: rerun this script with --bin <path-to-noodle> --revert
EOF
