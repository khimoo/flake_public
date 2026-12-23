#!/usr/bin/env bash
# Usage: plamo-lens [OUTPUT]. Without OUTPUT, the monitor that has the focus in niri.
set -euo pipefail

# One selection at a time. The overlay inherits the descriptor and unlocks it when the region is selected.
exec {PLAMO_LENS_LOCK_FD}> "$XDG_RUNTIME_DIR/plamo-lens.lock"
flock -n "$PLAMO_LENS_LOCK_FD" || exit 0
export PLAMO_LENS_LOCK_FD

export PLAMO_LENS_OUTPUT="${1:-$(niri msg --json focused-output | jq -r .name)}"
dir="$(mktemp -d -p "$XDG_RUNTIME_DIR" plamo-lens.XXXXXX)"
trap 'rm -r "$dir"' EXIT
export PLAMO_LENS_IMAGE="$dir/screen.ppm"
grim -t ppm -o "$PLAMO_LENS_OUTPUT" "$PLAMO_LENS_IMAGE"
quickshell -p "$PLAMO_LENS_QML"
