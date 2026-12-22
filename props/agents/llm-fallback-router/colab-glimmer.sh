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
  stop)
    IF_IDLE="0"
    if [[ "${2:-}" == "--if-idle" ]]; then
      IF_IDLE="1"
    elif [[ -n "${2:-}" ]]; then
      echo "Usage: colab-glimmer stop [--if-idle]" >&2
      exit 64
    fi
    if [[ ! -f "$FILE" ]]; then
      echo "No Colab Glimmer endpoint configured."
      exit 0
    fi
    # Read api_key inside Python so the secret never appears in process arguments.
    set +e
    python3 - "$FILE" "$IF_IDLE" <<'PY'
import json, os, sys, urllib.error, urllib.request

ep_path, if_idle = sys.argv[1], sys.argv[2]
with open(ep_path, encoding="utf-8") as f:
    data = json.load(f)
base_url = (data.get("base_url") or "").strip().rstrip("/")
api_key = (data.get("api_key") or "").strip()
if not base_url:
    os.remove(ep_path)
    print("Cleared empty Colab Glimmer endpoint.")
    sys.exit(0)

url = f"{base_url}/_control/shutdown" + ("?if_idle=1" if if_idle == "1" else "")
headers = {"Content-Length": "0"}
if api_key:
    headers["Authorization"] = f"Bearer {api_key}"
req = urllib.request.Request(url, data=b"", method="POST", headers=headers)
try:
    with urllib.request.urlopen(req, timeout=10) as resp:
        if resp.status == 200:
            os.remove(ep_path)
            print("Stopped Colab Glimmer runtime and cleared endpoint.")
            sys.exit(0)
        print(f"Unexpected response HTTP {resp.status} from Colab control endpoint.", file=sys.stderr)
        sys.exit(1)
except urllib.error.HTTPError as e:
    if e.code == 409 and if_idle == "1":
        print("Colab Glimmer is busy (another request in flight); skipping stop.")
        sys.exit(0)
    if e.code in (404, 502, 503, 504):
        os.remove(ep_path)
        print(f"Colab endpoint returned HTTP {e.code} (already stopped or older notebook); cleared local endpoint.")
        sys.exit(0)
    print(f"Colab shutdown failed with HTTP {e.code}.", file=sys.stderr)
    sys.exit(1)
except Exception as e:
    os.remove(ep_path)
    print(f"Colab endpoint unreachable ({e}); cleared local endpoint.")
    sys.exit(0)
PY
    RC=$?
    set -e
    curl -sf "$ROUTER_URL/health" && echo || true
    exit "$RC"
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
    echo "Usage: colab-glimmer {set <url> <api-key> [model]|stop [--if-idle]|clear|status|notebook}" >&2
    exit 64
    ;;
esac
