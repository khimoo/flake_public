label=$1
target=$2

machine=$(hermes machines list --json | jq -c --arg label "$label" \
  'first(.machines[] | select((.label | ascii_downcase) == ($label | ascii_downcase))) // empty')

if [ -n "$machine" ]; then
  if [ "$(jq -r .kind <<<"$machine")" != ssh ]; then
    # ssh 以外の接続はログインの情報を持つことがあるので、消して作り直さない。
    echo "Hermes の接続「$label」は ssh 以外の種類で登録済みです。名前を変えるか削除してください" >&2
    exit 1
  fi
  if [ "$(jq -r .target <<<"$machine")" = "ssh://$target" ]; then
    if [ "$(jq -r .agent_exec <<<"$machine")" = true ]; then
      hermes machines deny "$label"
    fi
    exit 0
  fi
  hermes machines remove "$label"
fi
hermes machines add "$label" "$target" --no-agent --no-test
