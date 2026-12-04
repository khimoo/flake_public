# xsaved の tweets/ をサーバー（serve_xsaved）の写しへ送る。xsaved は DB に書く前にこれを実行し、失敗したら書かない。
#   xsaved-publish           media/、meta/、gallery-dl の記録の順に送る
#   xsaved-publish --remove  標準入力の行（tweets/ からの相対パス）を、サーバーの写しから消す
#   xsaved-publish --hub     huggingface/hub を送る（バックアップに入れるモデル）
# xsaved はロックを持ったままこれを呼ぶので、ここでは手元のロックを取らない。
local_data="$XSAVED_LOCAL_DATA"
if [ "$XSAVED_CHECK_MOUNT" = true ] && ! mountpoint -q "$local_data"; then
  echo "xsaved-publish: $local_data がマウントされていません" >&2
  exit 1
fi
ssh_cmd=(ssh -F "$XSAVED_SSH_CONFIG")
remote="$XSAVED_SERVER"
remote_data="$XSAVED_REMOTE_DATA"
# 受け手はサーバーの中だけのロックを取る。バックアップの途中でファイルを入れ替えない。
rsync_cmd=(rsync -e "${ssh_cmd[*]}" --rsync-path="flock $remote_data/$XSAVED_REMOTE_LOCK rsync" --mkpath -a)

case "${1-}" in
  "")
    tweets="$local_data/tweets"
    # 登録済みのメディアは変わらないものとして扱う。手元で壊れたファイル（電源断で長さ 0 になったものなど）が、
    # 正常な写しを上書きしないようにする。--delete は付けない。手元のデータが欠けたときに写しまで消さない。
    if [ -d "$tweets/media" ]; then
      "${rsync_cmd[@]}" --ignore-existing "$tweets/media/" "$remote:$remote_data/tweets/media/"
    fi
    if [ -d "$tweets/meta" ]; then
      "${rsync_cmd[@]}" "$tweets/meta/" "$remote:$remote_data/tweets/meta/"
    fi
    # 記録はファイルの後に送る。先に届くと、その写しから復元したときに画像が取り直されない。
    # 記録は大きさと更新時刻が同じまま中身が変わりうる。
    if [ -f "$tweets/gallery-dl-archive.sqlite3" ]; then
      "${rsync_cmd[@]}" --checksum "$tweets/gallery-dl-archive.sqlite3" "$remote:$remote_data/tweets/"
    fi
    ;;
  --remove)
    paths=()
    while IFS= read -r path; do
      [ -n "$path" ] || continue
      case "/$path/" in
        //* | */../* | */./*)
          echo "xsaved-publish: tweets/ の中を指さないパスは消さない: $path" >&2
          exit 1
          ;;
      esac
      paths+=("$path")
    done
    [ "${#paths[@]}" -gt 0 ] || exit 0
    # 写しにないファイルがあっても成功させる。前回の delete が途中で止まったときに、同じコマンドで完了させるため。
    # まだ何も受け取っていないサーバーには tweets/ がない。消すものもないので成功にする。
    printf '%s\0' "${paths[@]}" |
      "${ssh_cmd[@]}" "$remote" "cd $remote_data && flock $XSAVED_REMOTE_LOCK sh -c 'cd tweets 2>/dev/null || exit 0; xargs -0 rm -f --'"
    ;;
  --hub)
    if [ -d "$local_data/huggingface/hub" ]; then
      "${rsync_cmd[@]}" "$local_data/huggingface/hub/" "$remote:$remote_data/huggingface/hub/"
    fi
    ;;
  *)
    echo "xsaved-publish: 不明な引数 $1" >&2
    exit 2
    ;;
esac
