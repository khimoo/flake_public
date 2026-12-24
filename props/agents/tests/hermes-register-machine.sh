# Runs the script $1 against the real hermes CLI, each case with its own HERMES_HOME.
script=$1

begin() {
  export HERMES_HOME="$TMPDIR/$1"
  mkdir "$HERMES_HOME"
  store="$HERMES_HOME/gateway-connections.json"
}
register() { bash -euo pipefail "$script" desktop "$1" "${2:-client}"; }
primary() { hermes machines list --json | jq -r '.machines[] | select(.primary) | .label'; }
machines() { hermes machines list --json | jq -c '[.machines[] | select(.kind != "local") | [.label, .target, .agent_exec]]'; }
expect() { test "$(machines)" = "$1" || { echo "expected $1, got $(machines)" >&2; exit 1; }; }

converges() {
  begin converges
  hermes machines add other other-host --no-test
  register desktop-ts
  expect '[["other","ssh://other-host",true],["desktop","ssh://desktop-ts",false]]'

  cp "$store" "$HERMES_HOME/before"
  register desktop-ts
  cmp "$store" "$HERMES_HOME/before"

  test "$(primary)" = desktop

  hermes machines allow desktop
  register desktop-ts
  expect '[["other","ssh://other-host",true],["desktop","ssh://desktop-ts",false]]'

  register moved-ts
  expect '[["other","ssh://other-host",true],["desktop","ssh://moved-ts",false]]'
  test "$(primary)" = desktop
}

hands_may_work_there() {
  begin hands
  before=$(primary)
  register desktop-ts hands
  expect '[["desktop","ssh://desktop-ts",true]]'
  test "$(primary)" = "$before"
  hermes machines deny desktop
  register desktop-ts hands
  expect '[["desktop","ssh://desktop-ts",true]]'
}

keeps_other_kinds() {
  begin keeps_other_kinds
  cat > "$store" <<'JSON'
{"version":2,"primary":"local","launchMode":"primary","lastUsed":"local","connections":[{"id":"local","kind":"local","label":"This device"},{"id":"desktop","kind":"remote","label":"Desktop","url":"https://example.invalid","authMode":"oauth"}]}
JSON
  cp "$store" "$HERMES_HOME/before"
  if register desktop-ts; then
    echo "a connection of another kind was accepted" >&2
    exit 1
  fi
  cmp "$store" "$HERMES_HOME/before"
}

(set -e; converges) &
a=$!
(set -e; keeps_other_kinds) &
b=$!
(set -e; hands_may_work_there) &
c=$!
wait "$a"
wait "$b"
wait "$c"
