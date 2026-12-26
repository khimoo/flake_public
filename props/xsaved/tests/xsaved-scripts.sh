# xsaved の publish.sh と xsaved.sh を、ssh と xsaved-env の代わりの記録係で動かす。
# 使い方: bash xsaved-scripts.sh <publish.sh> <xsaved.sh>
set -euo pipefail
publish=$1
wrapper=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

mkdir -p "$work/bin" "$work/local/tweets/media" "$work/local/tweets/meta/likes" "$work/remote"
# ssh -F <設定> <接続名> <コマンド...> を、サーバーのホームに見立てたディレクトリで実行する。
# サンドボックスには /usr/bin/env がないので、このシェルを直接指す。
stub() {
  printf '#!%s\n' "$BASH" >"$work/bin/$1"
  cat >>"$work/bin/$1"
  chmod +x "$work/bin/$1"
}
stub ssh <<'EOF'
[ "$1" = -F ] && shift 2
shift
printf '%s\n' "$*" >>"$FAKE_LOG"
cd "$FAKE_REMOTE_HOME" && exec bash -c "$*"
EOF
export PATH="$work/bin:$PATH" FAKE_LOG="$work/log" FAKE_REMOTE_HOME="$work/remote"
export XSAVED_LOCAL_DATA="$work/local" XSAVED_CHECK_MOUNT=false XSAVED_SSH_CONFIG=/dev/null XSAVED_SERVER=server
export XSAVED_REMOTE_DATA=.local/share/xsaved XSAVED_REMOTE_LOCK=write.lock
mkdir -p "$work/remote/.local/share/xsaved"
# まだ何も受け取っていないサーバーでも、消す一覧は成功する。
printf 'media/0_1.jpg\n' | bash -euo pipefail "$publish" --remove || fail "remove failed on a server without tweets/"
remote="$work/remote/.local/share/xsaved/tweets"
run() { bash -euo pipefail "$publish" "$@"; }

printf original >"$work/local/tweets/media/1_1.jpg"
printf '{}' >"$work/local/tweets/meta/likes/1_0.json"
printf archive1 >"$work/local/tweets/gallery-dl-archive.sqlite3"
run
[ "$(cat "$remote/media/1_1.jpg")" = original ] || fail "media was not sent"
[ -f "$remote/meta/likes/1_0.json" ] || fail "meta was not sent"
[ "$(cat "$remote/gallery-dl-archive.sqlite3")" = archive1 ] || fail "archive was not sent"
# 受け手はサーバーの中のロックを取り、記録はメディアと meta の後に届く。
grep -q '^flock .local/share/xsaved/write.lock rsync' "$work/log" || fail "rsync receiver does not take the server lock"
order=$(grep -o 'tweets/[a-z-]*' "$work/log" | tr '\n' ' ')
[ "$order" = "tweets/media tweets/meta tweets/ " ] || fail "unexpected send order: $order"

# 手元で長さ 0 になった登録済みのメディアは、写しを上書きしない。新しいメディアは届く。
: >"$work/local/tweets/media/1_1.jpg"
printf new >"$work/local/tweets/media/2_1.jpg"
# 記録は大きさと更新時刻が同じまま中身が変わりうる。
printf archive2 >"$work/local/tweets/gallery-dl-archive.sqlite3"
touch -r "$remote/gallery-dl-archive.sqlite3" "$work/local/tweets/gallery-dl-archive.sqlite3"
run
[ "$(cat "$remote/media/1_1.jpg")" = original ] || fail "an empty local file replaced the copy"
[ "$(cat "$remote/media/2_1.jpg")" = new ] || fail "new media was not sent"
[ "$(cat "$remote/gallery-dl-archive.sqlite3")" = archive2 ] || fail "changed archive with the same size and time was not sent"

# 消すのは一覧のファイルだけで、写しにないファイルがあっても成功する。
printf 'media/1_1.jpg\nmeta/likes/9_0.json\n' | run --remove
[ ! -e "$remote/media/1_1.jpg" ] || fail "listed file was not removed"
[ -f "$remote/media/2_1.jpg" ] || fail "an unlisted file was removed"
for bad in ../x /etc/passwd media/../../x .; do
  if printf '%s\n' "$bad" | run --remove 2>/dev/null; then fail "accepted a path outside tweets/: $bad"; fi
done

mkdir -p "$work/local/huggingface/hub/models--x"
printf w >"$work/local/huggingface/hub/models--x/w"
run --hub
[ -f "$work/remote/.local/share/xsaved/huggingface/hub/models--x/w" ] || fail "hub was not sent"

# xsaved.sh: サーバーは読むサブコマンドだけを実行し、手元は取得と登録のサブコマンドだけを排他にする。
stub gpu-queue <<'EOF'
echo "queue $*" >>"$FAKE_LOG"
if [[ -e $FAKE_LOG.again ]]; then
  rm "$FAKE_LOG.again"
  exit 75
fi
exit "${FAKE_QUEUE_STATUS:-0}"
EOF
stub xsaved-env <<'EOF'
exec "$@"
EOF
stub uv <<'EOF'
echo "uv $*" >>"$FAKE_LOG"
EOF
export UV_PROJECT_ENVIRONMENT="$work"
stub python <<'EOF'
echo "run $PYTHONPATH $*" >>"$FAKE_LOG"
EOF
stub flock <<'EOF'
echo "lock $1" >>"$FAKE_LOG"
shift
exec "$@"
EOF
export XSAVED_PROJECT_DIR=/app XDG_RUNTIME_DIR=/run/user/1 XSAVED_GPU_TASKS=/tasks
wrap() {
  : >"$FAKE_LOG"
  XSAVED_ROLE=$1 bash -euo pipefail "$wrapper" "${@:2}"
}
if wrap server sync 2>/dev/null; then fail "the server ran sync"; fi
if wrap server migrate 2>/dev/null; then fail "the server ran migrate"; fi
wrap server search q
grep -qx 'uv sync --project /app --frozen --inexact --no-install-project --extra ml' "$FAKE_LOG" || fail "server search did not sync ML dependencies"
grep -qx 'run /app/src -P -m xsaved search q' "$FAKE_LOG" || fail "server search did not run"
! grep -q '^lock' "$FAKE_LOG" || fail "server search took the lock"
for sub in sync ingest delete retry fetch; do
  wrap collect "$sub"
  grep -qx 'lock /run/user/1/xsaved-write.lock' "$FAKE_LOG" || fail "collect $sub did not take the exclusive lock"
done
for role in server collect; do
  wrap "$role" doctor
  grep -qx 'run /app/src -P -m xsaved doctor' "$FAKE_LOG" || fail "$role doctor did not run"
  ! grep -q '^lock' "$FAKE_LOG" || fail "$role doctor took the lock"
done
for sub in migrate "embed text" ocr tag tag-names frames status; do
  # shellcheck disable=SC2086
  wrap collect $sub
  ! grep -q '^lock' "$FAKE_LOG" || fail "collect $sub took the lock"
done
touch "$FAKE_LOG.again"
wrap collect frames
[[ $(grep -cx "queue --config /tasks run xsaved-frames --chunk 24" "$FAKE_LOG") == 2 ]] || fail "frames did not requeue"
[[ $(grep -c "^uv " "$FAKE_LOG") == 1 ]] || fail "repeated uv setup"
wrap collect embed images
grep -qx "queue --config /tasks run xsaved-embed-images --chunk 32" "$FAKE_LOG" || fail "embed images is not its own task"
wrap collect tag --limit=3
grep -qx "queue --config /tasks run xsaved-tag --limit=3" "$FAKE_LOG" || fail "manual limit changed"
status=0
FAKE_QUEUE_STATUS=1 wrap collect tag || status=$?
[[ $status == 1 ]] || fail "a failed chunk ended with $status"
if wrap collect embed --limit 3 text 2>/dev/null; then fail "embed ran without a task"; fi
! grep -q '^run' "$FAKE_LOG" || fail "embed computed outside the queue"
wrap compute embed text --chunk 32
[[ $(<"$FAKE_LOG") == "run /app/src -P -m xsaved embed text --chunk 32" ]] || fail "the task did more than compute"
echo "xsaved scripts passed"
