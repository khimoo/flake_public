# WSLg の X サーバ（DISPLAY=:0）が接続を受け付けるまで、最大 60 秒待つ。
# WSL の起動直後は、ユーザーの systemd が先に動き、XWayland がまだ立ち上がっていないことがある。
for _ in $(seq 1 60); do
  if xset -display :0 q >/dev/null 2>&1; then
    exit 0
  fi
  sleep 1
done
echo "fcitx5-wslg-wait-x: DISPLAY=:0 に 60 秒つながらない" >&2
exit 1
