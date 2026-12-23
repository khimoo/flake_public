#!/usr/bin/env bash
# Usage: plamo-paste. Opens the window that translates what you paste into it.
set -euo pipefail

PLAMO_PASTE_DIR="$(mktemp -d -p "$XDG_RUNTIME_DIR" plamo-paste.XXXXXX)"
export PLAMO_PASTE_DIR
trap 'rm -r "$PLAMO_PASTE_DIR"' EXIT
quickshell --no-duplicate -p "$PLAMO_PASTE_QML"
