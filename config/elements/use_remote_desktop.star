# 目的: 自分用サーバの GUI アプリを、waypipe と ssh で手元の画面に出す（docs/howtouse/tailscale.md）。
requires = ["find_home_server"]
needs = ["linux"]

def user_config(find_home_server):
    server = find_home_server.services["serve_remote_desktop"]["tailnet"]
    helper = shellApp("remote-desktop", [pkg("openssh"), pkg("waypipe")], concat(
        """options=(--xwls)
if [[ "${1:-}" == --video ]]; then
    options+=(--video h264)
    shift
fi

case "${1:-}" in
    ""|-*)
        echo 'usage: remote-desktop [--video] <command> [args...]' >&2
        exit 2
        ;;
esac

# ssh はコマンドと引数を連結してリモートのシェルへ渡す。
printf -v remote_command '%q ' "$@"
exec waypipe "${options[@]}" ssh """, server, ' "$remote_command"\n',
    ))
    return {"home": {"home.packages": [helper]}}
