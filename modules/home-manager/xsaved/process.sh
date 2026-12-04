# frames は何日も GPU のロックを持つので、止めないと新しいツイートの計算が待ち続ける。
systemctl --user stop xsaved-frames.service
status=0
xsaved embed text || status=1
xsaved ocr || status=1
xsaved embed images || status=1
xsaved tag || status=1
xsaved tag-names || status=1
xsaved embed text || status=1
systemctl --user start --no-block xsaved-frames.service
# 検索語の埋め込みとバックアップに使うので、計算で取得したモデルをサーバーへ送る。
xsaved-publish --hub || status=1

# サーバーには画面がなく、バックアップの失敗の通知が見えない。ここで確かめて、このホストで通知する。
# xsaved_backup をまだ選んでいないサーバー（秘密を置く前）では、記録がないので確かめない。
if ! last=$(ssh -F "$XSAVED_SSH_CONFIG" "$XSAVED_SERVER" "if systemctl --user cat xsaved-backup.service >/dev/null 2>&1; then cat $XSAVED_REMOTE_DATA/backup/last-success; else date +%s; fi"); then
  echo "xsaved-process: $XSAVED_SERVER のバックアップの記録を読めない" >&2
  status=1
elif [ $(($(date +%s) - last)) -gt $((48 * 3600)) ]; then
  echo "xsaved-process: $XSAVED_SERVER の最後のバックアップの成功が 48 時間より前（サーバーで journalctl --user -u xsaved-backup を確かめる）" >&2
  status=1
fi
exit "$status"
