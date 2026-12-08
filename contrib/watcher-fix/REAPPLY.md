# Noodle watcher fix: apply, restart, revert

## The bug
Noodle v0.1.5 can die with:

```
watch runtime directory: fsnotify: queue or buffer overflow
```

Noodle watches its runtime directory (`.noodle/`) with inotify. While idle it rewrote
`state.json`, `orders.json`, `pending-review.json` and `tickets.json` about once a second,
truncated an empty `control.ndjson` (which emits an event), and woke its own loop on
`orders.json` writes. The event queue filled faster than the loop drained it, so the loop
exited and, under a service manager, restarted in a loop.

The fix, in commit 0280cb7 on branch `fix/watcher-self-write-overflow`:

1. Return early from `processControlCommands` when `control.ndjson` is empty.
2. Wake the loop only when the event basename is `orders-next.json` or `control.ndjson`.
3. Skip `WriteFileAtomic` when the file already holds the same bytes, and refresh the
   `state.json` marker only when the orders changed.

Platforms: the inotify queue overflow is generic, so this applies to any Linux. macOS is untested.

Links: fork branch https://github.com/il00k/noodle/tree/fix/watcher-self-write-overflow ,
upstream issue https://github.com/poteto/noodle/issues/25

## Prerequisites
- git
- Go 1.25
- pnpm (builds the embedded UI)

## Find your noodle binary
```bash
mise where github:poteto/noodle   # directory holding the binary, if installed with mise
command -v noodle                # otherwise, the binary on PATH
```
Call the result `NOODLE_BIN`. The source checkout is `NOODLE_SRC`.

## Option A: use the script
```bash
bash apply-fix.sh --bin "$NOODLE_BIN" --src "$NOODLE_SRC"
```
The script clones or updates the fork branch, builds the UI if needed, runs `go test ./...`,
builds noodle, backs up the current binary to `<bin>.stock` (it never overwrites an existing
backup), installs the new one and prints its sha256. It never restarts anything.

## Option B: apply the patch by hand
```bash
git clone --branch v0.1.5 https://github.com/poteto/noodle.git "$NOODLE_SRC"
cd "$NOODLE_SRC"
git am /path/to/contrib/watcher-fix/0001-fix-loop-stop-self-triggered-watcher-cycles-and-idle.patch
pnpm --filter noodle-ui install --frozen-lockfile
pnpm --filter noodle-ui build
go test ./...
go build -o noodle-patched .
cp -n "$NOODLE_BIN" "$NOODLE_BIN.stock"
cp noodle-patched "$NOODLE_BIN"
```
Alternatively check out the branch directly: `git clone --branch fix/watcher-self-write-overflow https://github.com/il00k/noodle.git "$NOODLE_SRC"`.

## Restart
Restart your noodle process so it picks up the new binary, for example:
```bash
systemctl --user restart <your-noodle-service>
```
or stop it and run `noodle start` again by hand.

## Revert
```bash
bash apply-fix.sh --bin "$NOODLE_BIN" --revert
```
or by hand: `cp "$NOODLE_BIN.stock" "$NOODLE_BIN"`, then restart as above.

Note: a package manager reinstall (for example `mise install`) can replace the binary with the
stock one. Run the apply step again afterwards.
