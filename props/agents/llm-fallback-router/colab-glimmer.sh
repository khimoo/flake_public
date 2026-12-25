# Muse Glimmer 1.5 on a Colab L4, as the user service colab-glimmer.service: the service is the Colab session.
# The service calls `serve` and `release`; the other commands are for the user.
unit=colab-glimmer.service
session=glimmer
url="http://127.0.0.1:$COLAB_GLIMMER_PORT"
attach_request="$XDG_RUNTIME_DIR/colab-glimmer-attach"

forward() {
  # The runtime drops a long connection now and then, and the session outlives it.
  while true; do
    ssh -N -i "$RUNTIME_DIRECTORY/key" -o IdentitiesOnly=yes -o LogLevel=ERROR \
      -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      -o ServerAliveInterval=15 -o ExitOnForwardFailure=yes \
      -o ProxyCommand="colab ssh --proxy-mode -s $session -i $RUNTIME_DIRECTORY/key" \
      -L "127.0.0.1:$COLAB_GLIMMER_PORT:127.0.0.1:18080" root@colab-runtime || true
    sleep 2
  done
}

start() {
  echo "Starting Glimmer on Colab. This takes a few minutes."
  if ! systemctl --user start "$unit"; then
    journalctl --user -u "$unit" -n 15 --no-pager -o cat >&2
    exit 1
  fi
  echo "Glimmer is running. It stops by itself after 20 minutes without a request."
}

# Make the runtime with this endpoint the session. The CLI looks up its address and token by the endpoint.
adopt() {
  local sessions="$HOME/.config/colab-cli/sessions.json"
  [[ -s "$sessions" ]] || echo '{}' >"$sessions"
  jq --arg name "$session" --arg endpoint "$1" \
    '.[$name] = {name: $name, endpoint: $endpoint, token: "", url: ""}' "$sessions" >"$RUNTIME_DIRECTORY/sessions"
  cat "$RUNTIME_DIRECTORY/sessions" >"$sessions"
}

case "${1:-status}" in
  start)
    start
    ;;
  attach)
    # Only on request: the runtime is stopped with the service, so it must not be one that is used for other work.
    mapfile -t endpoints < <(colab sessions | sed -nE 's/^\[\?\] (\S+) \| Hardware: (L4|A100) .*/\1/p')
    if [[ ${#endpoints[@]} -ne 1 ]]; then
      echo "Found ${#endpoints[@]} browser runtimes with an L4 or A100. Connect exactly one in Colab first." >&2
      exit 1
    fi
    echo "${endpoints[0]}" >"$attach_request"
    start
    ;;
  stop)
    if [[ "${2:-}" == "--if-idle" ]] &&
      curl -sf --max-time 10 "$url/activity" | jq -e '.active_requests > 0' >/dev/null; then
      echo "Glimmer is busy (another request in flight); skipping stop."
      exit 0
    fi
    systemctl --user stop "$unit"
    echo "Glimmer is stopped."
    ;;
  status)
    state=$(systemctl --user show -P ActiveState "$unit")
    configured=false
    [[ "$state" == active ]] && configured=true
    echo "colab_configured: $configured"
    echo "$unit: $state $(systemctl --user show -P StatusText "$unit")"
    ;;
  login)
    # Asks for a login when there is none, and shows the remaining compute units.
    colab usage
    ;;
  serve)
    rm -f "$RUNTIME_DIRECTORY"/key*
    ssh-keygen -q -t ed25519 -N '' -f "$RUNTIME_DIRECTORY/key"
    if [[ -e "$attach_request" ]]; then
      adopt "$(cat "$attach_request")"
      rm "$attach_request"
    else
      systemd-notify --status="asking Google for an L4"
      # One request only: users report blocked accounts after many retries (googlecolab/google-colab-cli#282).
      COLAB_CLI_ASSIGN_RETRIES=0 colab new -s "$session" --gpu L4
    fi
    # Ends when the runtime does: idle for too long, or taken away by Colab.
    colab exec -s "$session" -f "$COLAB_GLIMMER_SCRIPT" --timeout 0 | {
      while read -r line && [[ "$line" != READY ]]; do
        echo "$line"
        systemd-notify --status="$line"
      done
      [[ "${line:-}" == READY ]]
      forward &
      forwarder=$!
      curl -sf --retry 60 --retry-delay 1 --retry-all-errors -o /dev/null "$url/health"
      systemd-notify --ready --status="serving"
      cat
      kill "$forwarder"
    }
    ;;
  release)
    colab stop -s "$session"
    ;;
  *)
    echo "Usage: colab-glimmer {start|attach|stop [--if-idle]|status|login}" >&2
    exit 64
    ;;
esac
