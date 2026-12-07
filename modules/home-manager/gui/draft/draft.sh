state="${XDG_STATE_HOME:-$HOME/.local/state}"
dir="$state/niri-overlay"
mkdir -p "$dir"
old="$state/qml-overlay-compositor/draft.md"
if [[ ! -e "$dir/draft.md" && -s "$old" ]]; then
  cp "$old" "$dir/draft.md"
fi
# SDL3 ではこの変数が、ng の設定する SDL_VIDEODRIVER より優先される。
export SDL_VIDEO_DRIVER=wayland SDL_APP_ID=draft
exec ng -f --geometry 90x28 -- --cmd 'set title titlestring=draft' -c "luafile $draft_lua" "$dir/draft.md"
