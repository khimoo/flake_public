# mimikopi-env の中で動く。曲の変換と順番待ちは stem-fission（command.sh）が受け持ち、
# 耳コピのスキルは、自分の GPU のタスクの中からここを直接呼ぶ。
# STEM_FISSION_FILES、STEM_FISSION_SOURCE、STEM_FISSION_WEIGHTS は default.nix が渡す。
usage() {
  echo "usage: stem-fission-core install | separate [--quality Q] [--stems A,B] --out-dir DIR WAV" >&2
  exit 2
}

# 呼び出し元（スキルのアダプタ）の uv と Python の設定を持ち込まない。
unset VIRTUAL_ENV PYTHONPATH PYTHONHOME
venv=$MIMIKOPI_DATA_DIR/stem-fission/venv
# torch の numpy との変換は使わないので、numpy を入れない。
export PYTHONWARNINGS="ignore:Failed to initialize NumPy:UserWarning"

case ${1:-} in
  install)
    UV_PROJECT_ENVIRONMENT=$venv uv sync --quiet --frozen --project "$STEM_FISSION_FILES"
    # uv が取得した Python は、CA 証明書を NixOS に無い場所で探す。
    SSL_CERT_FILE=${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt} \
      exec "$venv/bin/python" "$STEM_FISSION_FILES/weights.py" "$STEM_FISSION_WEIGHTS"
    ;;
  separate)
    shift
    if [ ! -x "$venv/bin/python" ]; then
      echo "stem-fission-core: 環境が無い。先に stem-fission-core install を実行する" >&2
      exit 1
    fi
    PYTHONPATH=$STEM_FISSION_SOURCE \
      exec "$venv/bin/python" "$STEM_FISSION_FILES/separate.py" --weights "$STEM_FISSION_WEIGHTS" "$@"
    ;;
  *) usage ;;
esac
