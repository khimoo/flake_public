# $EDITOR / $VISUAL として呼ばれ、ng のウィンドウでファイルを開いて、閉じるまで待つ（ng -f）。
# Wayland の画面が無いとき（SSH 越し、仮想コンソール）は、端末の nvim で開く。
# ng が失敗した後に nvim でやり直すことはしない。終了コード 1 は、:cq で編集を取り消したときと区別できないため。
socket=${WAYLAND_DISPLAY:-}
case $socket in
  "" | /*) ;;
  *) socket=${XDG_RUNTIME_DIR:-}/$socket ;;
esac

if [ -z "${SSH_CONNECTION:-}" ] && [ -n "$socket" ] && [ -S "$socket" ]; then
  export SDL_VIDEO_DRIVER=wayland SDL_APP_ID=ng-edit
  exec ng -f -- "$@"
fi
exec nvim "$@"
