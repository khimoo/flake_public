# 手元とサーバーの checkout を同じコミットにし、手元から DB のスキーマを上げる。
app="$XSAVED_PROJECT_DIR"
if [ ! -d "$app/.git" ]; then
  echo "xsaved-update: $app がありません。開発用の checkout から git clone で作成してください（docs/howtouse/xsaved.md）" >&2
  exit 1
fi
remote() { ssh -F "$XSAVED_SSH_CONFIG" "$XSAVED_SERVER" "$@"; }
timers=(xsaved-sync.timer xsaved-process.timer)
frames=inactive
systemctl --user stop "${timers[@]}"
restart() {
  systemctl --user start "${timers[@]}"
  if [ "$frames" = active ]; then systemctl --user start --no-block xsaved-frames.service; fi
  remote systemctl --user start --no-block xsaved-web-server.service
}
trap restart EXIT

# 動いている取得と計算の終わりを待つ。スキーマを上げるあいだに古いコードが DB に書かないようにする。
# 動いている oneshot は activating なので、is-active では待てない。
running() {
  local unit
  for unit in "$@"; do
    case $(systemctl --user show -p ActiveState --value "$unit") in
      active | activating | deactivating | reloading) return 0 ;;
    esac
  done
  return 1
}
while running xsaved-sync.service xsaved-process.service; do sleep 10; done
# xsaved-process は終わるときに frames を起動するので、待った後で止める。動画のフレームの計算は、動いていたときだけ、
# 取り込んだコードで続きから起動し直す。止めていたのは、GPU を使いたいユーザーが止めたからかもしれない。
frames=$(systemctl --user is-active xsaved-frames.service || true)
systemctl --user stop xsaved-frames.service
# 手で動かしている取得（gallery-dl、ingest、delete）も待ち、終わるまで新しく始めさせない。
exec 9>"${XDG_RUNTIME_DIR:?}/xsaved-write.lock"
flock 9

# 新しいスキーマで壊れても戻せるよう、上げる前の DB を写す。
# xsaved_backup をまだ選んでいないサーバー（秘密を置く前）では写さない。
if remote systemctl --user cat xsaved-backup.service >/dev/null 2>&1; then
  remote systemctl --user start xsaved-backup.service
fi
remote systemctl --user stop xsaved-web-server.service

# サーバーへ先に送り、届いてから手元を進める。逆にすると、送れなかったときに両側が別のコミットのまま再開し、
# 手元の定期実行が新しいスキーマに上げてしまう。
git -C "$app" fetch
git -C "$app" merge-base --is-ancestor HEAD '@{upstream}'
branch=$(git -C "$app" symbolic-ref --short HEAD)
# サーバーには GitHub の鍵を置かないので、手元から送る。サーバーの checkout は receive.denyCurrentBranch=updateInstead。
GIT_SSH_COMMAND="ssh -F $XSAVED_SSH_CONFIG" git -C "$app" push "$XSAVED_SERVER:$XSAVED_REMOTE_PROJECT" "@{upstream}:refs/heads/$branch"
git -C "$app" log --oneline 'HEAD..@{upstream}'
git -C "$app" merge --ff-only '@{upstream}'
xsaved migrate
