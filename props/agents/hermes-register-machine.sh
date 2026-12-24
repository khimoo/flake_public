# hermes-register-machine <名前> <ssh の接続先> client|hands
#   client: このマシンのアプリが、起動時に開く接続にする。手元のエージェントには、その上でのコマンド実行を許可しない。
#   hands:  このマシンの Hermes に、その上でのコマンド実行とファイルの編集を許可する。
label=$1
target=$2
role=$3

find_machine() {
  hermes machines list --json | jq -c --arg label "$label" \
    'first(.machines[] | select((.label | ascii_downcase) == ($label | ascii_downcase))) // empty'
}

machine=$(find_machine)
if [ -n "$machine" ] && [ "$(jq -r .kind <<<"$machine")" != ssh ]; then
  # ssh 以外の接続はログインの情報を持つことがあるので、消して作り直さない。
  echo "Hermes の接続「$label」は ssh 以外の種類で登録済みです。名前を変えるか削除してください" >&2
  exit 1
fi
if [ -n "$machine" ] && [ "$(jq -r .target <<<"$machine")" != "ssh://$target" ]; then
  hermes machines remove "$label"
  machine=
fi
if [ -z "$machine" ]; then
  hermes machines add "$label" "$target" --no-agent --no-test
  machine=$(find_machine)
fi

case $role in
  client)
    if [ "$(jq -r .agent_exec <<<"$machine")" = true ]; then
      hermes machines deny "$label"
    fi
    # 起動時に開く接続を選ぶコマンドはないので、アプリの設定画面と同じ関数を呼ぶ。
    if [ "$(jq -r .primary <<<"$machine")" != true ]; then
      "$HERMES_PYTHON" -I -c 'import sys; from hermes_cli.gateway_connections import set_primary; set_primary(sys.argv[1])' \
        "$(jq -r .id <<<"$machine")"
    fi
    ;;
  hands)
    if [ "$(jq -r .agent_exec <<<"$machine")" != true ]; then
      hermes machines allow "$label"
    fi
    ;;
  *)
    echo "usage: hermes-register-machine <名前> <接続先> client|hands" >&2
    exit 2
    ;;
esac
