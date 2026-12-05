# ML の依存を取得できないときも sync を動かせるよう、計算するサブコマンドだけに ml を付ける。
# --inexact で既存の ML 依存を残すため、取得と計算で venv を共有できる。
case "${1-}" in
  ocr | embed | tag | frames | search | serve) extra=(--extra "${XSAVED_ML_EXTRA:-ml}") ;;
  *) extra=() ;;
esac
# shellcheck disable=SC2016
run=(xsaved-env bash -e -c '
  extra_count=$1
  shift
  uv sync --project "$XSAVED_PROJECT_DIR" --frozen --inexact --no-install-project "${@:1:extra_count}"
  shift "$extra_count"
  export PYTHONPATH="$XSAVED_PROJECT_DIR/src"
  exec "$UV_PROJECT_ENVIRONMENT/bin/python" -P -m xsaved "$@"
' xsaved "${#extra[@]}" "${extra[@]}" "$@")
case "$XSAVED_ROLE:${1-}" in
  # サーバーの tweets/ は collect_xsaved のホストから受け取る写しで、DB のスキーマもそちらが上げる。
  # ここで書くと、写しと DB が送り手の知らない状態になる。
  server:doctor | server:status | server:search | server:similar | server:serve | server:-h | server:--help) exec "${run[@]}" ;;
  server:*)
    echo "xsaved: このホストは検索だけを受け持つ。${1-} は collect_xsaved のホストで実行する" >&2
    exit 2
    ;;
  # DB だけに書くサブコマンドはロックを取らない。計算は何時間も動き、そのあいだ取得を止めないため。
  *:doctor | *:migrate | *:status | *:search | *:similar | *:serve | *:ocr | *:embed | *:tag | *:tag-names | *:frames) exec "${run[@]}" ;;
  # gallery-dl、ingest、delete を実行するサブコマンドは排他にする。共有にすると、別の xsaved が取得したファイルを、
  # サーバーへ送る前に ingest が DB に登録しうる。XSAVED_PUBLISH はこのロックを持ったまま呼ばれるので、そちらでは取らない。
  *) exec flock "${XDG_RUNTIME_DIR:?}/xsaved-write.lock" "${run[@]}" ;;
esac
