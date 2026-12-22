# Manage the dynamic Colab Muse Glimmer 1.5 endpoint used by llm-fallback-router.
DIR="${XDG_CACHE_HOME:-$HOME/.cache}/colab-glimmer"
FILE="$DIR/endpoint.json"
ROUTER_URL="${LLM_ROUTER_URL:-http://127.0.0.1:8082}"

case "${1:-status}" in
  set)
    if [[ $# -lt 3 ]]; then
      echo "Usage: colab-glimmer set <https://xxxx.trycloudflare.com> <api-key> [model]" >&2
      exit 64
    fi
    URL="${2%/}"
    URL="${URL%/v1}"
    KEY="$3"
    MODEL="${4:-muse-glimmer-1.5}"
    mkdir -p "$DIR"
    chmod 700 "$DIR"
    python3 -c 'import json, sys; print(json.dumps({"base_url": sys.argv[1], "api_key": sys.argv[2], "model": sys.argv[3]}, indent=2))' \
      "$URL" "$KEY" "$MODEL" > "$FILE.tmp"
    chmod 600 "$FILE.tmp"
    mv "$FILE.tmp" "$FILE"
    echo "Updated Colab Glimmer endpoint -> $URL (model=$MODEL)"
    curl -sf "$ROUTER_URL/health" && echo || true
    ;;
  clear)
    rm -f "$FILE"
    echo "Cleared Colab Glimmer endpoint (router will use local Qwen4 directly)."
    curl -sf "$ROUTER_URL/health" && echo || true
    ;;
  status)
    if [[ -f "$FILE" ]]; then
      python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("Configured:", d.get("base_url"), "model:", d.get("model"))' "$FILE"
    else
      echo "Configured: none (using local Qwen4 fallback)"
    fi
    curl -sf "$ROUTER_URL/health" && echo || echo "Router not reachable at $ROUTER_URL"
    ;;
  notebook)
    echo "${COLAB_GLIMMER_NOTEBOOK:?notebook path not set}"
    ;;
  *)
    echo "Usage: colab-glimmer {set <url> <api-key> [model]|clear|status|notebook}" >&2
    exit 64
    ;;
esac
