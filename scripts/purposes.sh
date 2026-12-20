#!/usr/bin/env bash
# Diagnostics for the purposes configuration. Run from any directory; see scripts/purposes-cli/purposes.py.
#
#   purposes.sh why <host> [<user>] <element>
#   purposes.sh explain <host> <element>
#   purposes.sh affected <changed-path>...
#   purposes.sh graph <out.html>
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
exec python3 "$repo/scripts/purposes-cli/purposes.py" "$repo" "$@"
