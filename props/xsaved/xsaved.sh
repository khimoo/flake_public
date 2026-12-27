# ML の依存を取得できないときも sync を動かせるよう、計算するサブコマンドだけに ml を付ける。
# --inexact で既存の ML 依存を残すため、取得と計算で venv を共有できる。
case "${1-}" in
  ocr | embed | tag | frames | search | serve) extra=(--extra "${XSAVED_ML_EXTRA:-ml}") ;;
  *) extra=() ;;
esac
# shellcheck disable=SC2016
command=(xsaved-env bash -e -c '
  export PYTHONPATH="$XSAVED_PROJECT_DIR/src"
  exec "$UV_PROJECT_ENVIRONMENT/bin/python" -P -m xsaved "$@"
' xsaved)
sync_env() {
  xsaved-env uv sync --project "$XSAVED_PROJECT_DIR" --frozen --inexact --no-install-project "${extra[@]}"
}
case "$XSAVED_ROLE:${1-}" in
  # GPU Queue のタスクの中。依存は、列に並ぶ前に collect が揃える。
  compute:*) exec "${command[@]}" "$@" ;;
  # サーバーの tweets/ は collect_xsaved のホストから受け取る写しで、DB のスキーマもそちらが上げる。
  # ここで書くと、写しと DB が送り手の知らない状態になる。
  server:doctor | server:status | server:search | server:similar | server:serve | server:-h | server:--help) sync_env; exec "${command[@]}" "$@" ;;
  server:*)
    echo "xsaved: このホストは検索だけを受け持つ。${1-} は collect_xsaved のホストで実行する" >&2
    exit 2
    ;;
  collect:search | collect:serve | collect:doctor)
    export XSAVED_DEVICE=cpu
    sync_env
    exec "${command[@]}" "$@"
    ;;
  collect:embed | collect:tag | collect:frames)
    case "$1:${2-}" in
      embed:text | embed:images)
        task=xsaved-embed-$2 size=32
        shift
        ;;
      tag:*) task=xsaved-tag size=64 ;;
      frames:*) task=xsaved-frames size=24 ;;
      *)
        echo "usage: xsaved embed text|images [--limit N | --chunk N]" >&2
        exit 2
        ;;
    esac
    shift
    sync_env
    # 世代の切り替えを越えて動くので、呼び出しのたびに宣言を読み直さず、起動したときのタスクを使い続ける。
    queue=(gpu-queue --config "$XSAVED_GPU_TASKS" run "$task" "$@")
    for arg in "$@"; do
      case "$arg" in
        --limit | --limit=* | --chunk | --chunk=*) exec "${queue[@]}" ;;
      esac
    done
    while true; do
      if "${queue[@]}" --chunk "$size"; then exit 0; else status=$?; fi
      if [[ $status != 75 ]]; then exit "$status"; fi
    done
    ;;
  # DB だけに書くサブコマンドはロックを取らない。計算は何時間も動き、そのあいだ取得を止めないため。
  *:migrate | *:status | *:similar | *:ocr | *:tag-names) sync_env; exec "${command[@]}" "$@" ;;
  # gallery-dl、ingest、delete を実行するサブコマンドは排他にする。共有にすると、別の xsaved が取得したファイルを、
  # サーバーへ送る前に ingest が DB に登録しうる。XSAVED_PUBLISH はこのロックを持ったまま呼ばれるので、そちらでは取らない。
  *) sync_env; exec flock "${XDG_RUNTIME_DIR:?}/xsaved-write.lock" "${command[@]}" "$@" ;;
esac
