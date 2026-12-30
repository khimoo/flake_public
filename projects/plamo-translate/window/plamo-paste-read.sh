#!/usr/bin/env bash
# Save the clipboard to a new file. Prints "text" or "image" and the path, or nothing if it holds neither.
set -euo pipefail

types="$(wl-paste --list-types || true)"
image="$(grep -m 1 -xE 'image/(png|jpeg|webp|bmp)' <<< "$types" || true)"
text=""
if grep -qE '^(text/plain|UTF8_STRING|STRING)' <<< "$types"; then
  text="$(wl-paste --no-newline --type text)"
fi
# An image that is copied in a browser can come with its address. A table or a document can come with a picture of it.
if [[ -n "$image" && ( -z "$text" || "$text" =~ ^[a-z]+:[^[:space:]]+$ ) ]]; then
  kind=image
elif [[ -n "$text" ]]; then
  kind=text
else
  exit 0
fi

rm -f "$PLAMO_PASTE_DIR"/content.*
file="$(mktemp "$PLAMO_PASTE_DIR/content.XXXXXX")"
if [[ $kind == image ]]; then
  wl-paste --type "$image" > "$file"
else
  printf '%s' "$text" > "$file"
fi
printf '%s\t%s\n' "$kind" "$file"
