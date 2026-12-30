# Run a coding task in T3 Code with pstack-t3 ($poteto-mode) and wait for the reply.
# Prints T3's JSON ({threadId, status, reply, error}).
# Exit: 0 done, 1 failed/stopped, 2 waiting for the user's answer in the T3 GUI, 64 invalid invocation.
usage() {
  printf '%s\n' \
    'Usage: t3-pstack-run [--provider <name>] [--model <slug>] [--] <repo-dir> "<task>"' \
    'Flags override T3_PSTACK_PROVIDER and T3_PSTACK_MODEL.' \
    'A provider without a model takes the model that pstack uses for that provider (roles.json).' \
    'A model without a provider runs on claudeAgent.' \
    'Without both, claudeAgent is taken from roles.json, or the first provider there if it lists no claudeAgent.' \
    'For Codex, pass --provider codex.'
}

usage_error() {
  printf '%s\n' "$1" >&2
  usage >&2
  exit 64
}

PROVIDER=${T3_PSTACK_PROVIDER:-}
MODEL=${T3_PSTACK_MODEL:-}
while (( $# )); do
  case "$1" in
    --provider|--model)
      [[ -n ${2:-} && $2 != -* ]] || usage_error "$1 requires a value."
      if [[ $1 == --provider ]]; then
        PROVIDER=$2
      else
        MODEL=$2
      fi
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) usage_error "Unknown option: $1" ;;
    *) break ;;
  esac
done
[[ $# == 2 ]] || usage_error 'Expected a repository path and a task.'
if [[ -n $MODEL ]]; then
  PROVIDER=${PROVIDER:-claudeAgent}
else
  ROLES=${XDG_CONFIG_HOME:-$HOME/.config}/pstack-t3/roles.json
  SEAT=$(jq -r --arg named "$PROVIDER" --arg preferred "${PROVIDER:-claudeAgent}" '
    [(.roles["hardest tasks"], .roles[]) | .. | objects
      | select((.providerInstanceId? // "") != "" and (.model? // "") != "")] as $seats
    | first(($seats[] | select(.providerInstanceId == $preferred)), ($seats[] | select($named == "")))
    | "\(.providerInstanceId)\t\(.model)"' "$ROLES") || SEAT=
  [[ -n $SEAT ]] || usage_error "No model for ${PROVIDER:-any provider} in $ROLES: pass --model."
  IFS=$'\t' read -r PROVIDER MODEL <<< "$SEAT"
fi
[[ $PROVIDER != -* && $MODEL != -* ]] || usage_error 'Invalid provider or model value.'
case "${PROVIDER,,}/${MODEL,,}" in
  *astra*) usage_error 'Astra providers and models are not allowed.' ;;
esac

REPO=$(cd -- "$1" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || usage_error "Not a Git repository: $1"
TASK=$2
PORT=3773
PSTACK=$HOME/.local/share/pstack-t3

if [ ! -d "$PSTACK" ]; then
  echo "$PSTACK is missing: switch flake_public with the t3code component" >&2
  exit 1
fi
if ! curl -sf -o /dev/null "http://127.0.0.1:$PORT/"; then
  systemctl --user start t3code.service
  for _ in $(seq 60); do curl -sf -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 1; done
fi

cd "$REPO"
if ! registration=$(t3 project add . 2>&1); then
  if [[ $registration != *ProjectAlreadyExistsError* ]]; then
    printf '%s\n' "$registration" >&2
    exit 1
  fi
fi

PROMPT="\$poteto-mode $TASK

If the skill is not listed, read $PSTACK/skills/poteto-mode/SKILL.md before starting. Do not install skills into the repository.
Do not select Astra models or use codex-astra, including for child agents.
When all work (including every child agent) is finished and you are ready to send your final reply, if the \`colab-glimmer\` command exists on this host (\`command -v colab-glimmer\`) and \`colab-glimmer status\` shows \`colab_configured: true\`, run \`colab-glimmer stop --if-idle\` so the Colab GPU does not burn compute units while idle (skip if you are only pausing for a user question or another thread is active).
Do not push or open a PR unless the task above says so. In your final reply, list every child agent you started with its provider and model."

exec t3 thread start . "$PROMPT" --title "$(printf '%s' "$TASK" | head -c 60)" \
  --provider "$PROVIDER" --model "$MODEL" --wait --json
