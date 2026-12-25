# Muse Glimmer 1.5 on a Colab GPU, as the user service colab-glimmer.service: the service is the Colab session.
# The service calls `serve` and `release`; the other commands are for the user.
unit=colab-glimmer.service
session=glimmer
url="http://127.0.0.1:$COLAB_GLIMMER_PORT"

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

allocate() {
  # Since late November 2026 Google answers most CLI requests for these GPUs with 503, while the browser gets
  # them (googlecolab/google-colab-cli#282). Glimmer needs 24 GB, so the T4 that is always available is no
  # substitute. Users report blocked accounts after many retries, so each GPU is asked for twice.
  local gpu
  for gpu in L4 A100; do
    systemd-notify --status="asking Google for an $gpu"
    COLAB_CLI_ASSIGN_RETRIES=1 colab new -s "$session" --gpu "$gpu" && return
  done
  echo "Google did not provide a GPU. Try again later."
  return 1
}

case "${1:-status}" in
  start)
    echo "Starting Glimmer on Colab. This takes a few minutes."
    if ! systemctl --user start "$unit"; then
      journalctl --user -u "$unit" -n 15 --no-pager -o cat >&2
      exit 1
    fi
    echo "Glimmer is running. It stops by itself after 20 minutes without a request."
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
    allocate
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
    echo "Usage: colab-glimmer {start|stop [--if-idle]|status|login}" >&2
    exit 64
    ;;
esac
