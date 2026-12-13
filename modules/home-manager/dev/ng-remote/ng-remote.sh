# 自分用サーバ（NG_REMOTE_HOST）の ~/sagyo 配下を sshfs でマウントし、手元の ng で開く。
# 使い方は docs/howtouse/sshfs.md。

host=$NG_REMOTE_HOST
mnt_base=$HOME/mnt

usage() {
  cat <<'EOF'
使い方:
  ng-remote <プロジェクト> [nvim引数...]  サーバの ~/sagyo/<プロジェクト> をマウントして ng で開く
  ng-remote . [nvim引数...]               サーバの ~/sagyo 全体をマウントして ng で開く
  ng-remote -l                            サーバの ~/sagyo にあるディレクトリ一覧を表示する
  ng-remote -u <プロジェクト|パス>        マウントを解除する
EOF
  active=$(findmnt -rn -t fuse.sshfs -o TARGET,SOURCE 2>/dev/null || true)
  if [ -n "$active" ]; then
    echo ""
    echo "現在の sshfs マウント:"
    while IFS= read -r line; do
      echo "  $line"
    done <<<"$active"
  fi
}

validate_rel_project() {
  case $1 in
    "" | /* | .. | ../* | */../* | */..)
      echo "ng-remote: 不正なプロジェクト名です: $1" >&2
      exit 1
      ;;
  esac
}

resolve_mount_dir() {
  if [ "$1" = "." ]; then
    echo "$mnt_base/sagyo"
  else
    validate_rel_project "$1"
    echo "$mnt_base/$1"
  fi
}

unmount_target() {
  local target=$1
  local mnt_dir
  case $target in
    /*) mnt_dir=$target ;;
    ~/*) mnt_dir=$HOME/${target#"~/"} ;;
    */*) mnt_dir=$(cd "$(dirname "$target")" && pwd)/$(basename "$target") ;;
    *) mnt_dir=$(resolve_mount_dir "$target") ;;
  esac

  if [ -z "$(findmnt -rn -M "$mnt_dir" 2>/dev/null || true)" ]; then
    echo "ng-remote: $mnt_dir はマウントされていません" >&2
    exit 1
  fi

  local fusermount_bin=/run/wrappers/bin/fusermount3
  if [ ! -x "$fusermount_bin" ]; then
    fusermount_bin=fusermount3
  fi
  "$fusermount_bin" -u "$mnt_dir"
  rmdir "$mnt_dir" 2>/dev/null || true
}

case ${1-} in
  "" | -h | --help)
    usage
    exit 0
    ;;
  -l | --list)
    exec ssh "$host" 'ls -1 sagyo'
    ;;
  -u | --unmount)
    if [ -z "${2-}" ]; then
      echo "ng-remote: 解除する対象を指定してください" >&2
      usage >&2
      exit 1
    fi
    unmount_target "$2"
    exit 0
    ;;
  -*)
    echo "ng-remote: 不明なオプションです: $1" >&2
    usage >&2
    exit 1
    ;;
esac

project=$1
shift

if [ "$project" = "." ]; then
  remote_path=sagyo
else
  validate_rel_project "$project"
  remote_path=sagyo/$project
fi
mnt_dir=$(resolve_mount_dir "$project")

fstype=$(findmnt -rn -o FSTYPE -M "$mnt_dir" 2>/dev/null || true)
if [ -n "$fstype" ]; then
  if [ "$fstype" != "fuse.sshfs" ]; then
    echo "ng-remote: $mnt_dir には sshfs 以外 ($fstype) がマウントされています" >&2
    exit 1
  fi
  if ! ls "$mnt_dir" >/dev/null 2>&1; then
    echo "ng-remote: $mnt_dir のマウントが応答しません。ng-remote -u $project で解除してください" >&2
    exit 1
  fi
else
  if [ -e "$mnt_dir" ] && [ -n "$(ls -A "$mnt_dir" 2>/dev/null || true)" ]; then
    echo "ng-remote: $mnt_dir が空でないためマウントできません" >&2
    exit 1
  fi
  mkdir -p "$mnt_dir"
  # 既定の dcache_timeout=20 秒だとリモート側の編集直後に stat が古い時刻を返すため 1 秒に縮める。
  sshfs "$host:$remote_path" "$mnt_dir" \
    -o reconnect,ServerAliveInterval=60,dcache_stat_timeout=1,attr_timeout=1
fi

cd "$mnt_dir"
if [ "$#" -eq 0 ]; then
  set -- .
fi
export SDL_VIDEO_DRIVER=wayland
exec ng -- -c "luafile $NG_REMOTE_LUA" "$@"
