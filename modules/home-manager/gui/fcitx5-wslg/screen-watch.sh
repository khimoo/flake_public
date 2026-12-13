# WSLg の画面構成（モニターの抜き差し）が変わったら fcitx5 を再起動する。
# fcitx5 は画面の構成を起動時にしか読まないので、変わった後は候補ウィンドウが見えなくなる。
export DISPLAY=:0

layout() { xrandr --listmonitors 2>/dev/null || true; }

prev=$(layout)
while :; do
  sleep 5
  cur=$(layout)
  # XWayland の再起動中は空になるので、戻るのを待つ
  [ -z "$cur" ] && continue
  if [ -z "$prev" ]; then
    prev=$cur
    continue
  fi
  [ "$cur" = "$prev" ] && continue
  # 変化が落ち着いてから取り直す
  sleep 3
  settled=$(layout)
  [ -n "$settled" ] && cur=$settled
  systemctl --user restart fcitx5-daemon.service || true
  prev=$cur
done
