file="${TMPDIR:-/tmp}/draft-$(date +%Y%m%d-%H%M%S)-$$.md"
# SDL3 ではこの変数が、ng の設定する SDL_VIDEODRIVER より優先される。
export SDL_VIDEO_DRIVER=wayland SDL_APP_ID=niri-draft
if ng -f --geometry 90x28 -- --cmd 'set title titlestring=draft' -- "$file" && [[ -s "$file" ]]; then
  wl-copy < "$file"
fi
