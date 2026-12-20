#!/usr/bin/env bash
# Run from any directory. This never switches a system or a home generation.
#
#   check.sh          every host's assertions and package set, every home, every check of this system,
#                     the configurations that must stop (tests/rejections.nix), the purposes CLI on the
#                     real hosts, and the whitespace of the diff
#   check.sh --full   also the toplevel of every host and the checks of every system (nix flake check)
#
# Nix builds only the checks whose inputs changed. What each check guards: docs/howtouse/validation.md.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

case ${1:-} in
  "" | --full) ;;
  *)
    echo "usage: $0 [--full]" >&2
    exit 2
    ;;
esac

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

nix_eval() {
  nix eval --json --no-update-lock-file "$@"
  printf '\n'
}

nix_eval .#nixosConfigurations --apply 'hosts: builtins.mapAttrs (name: h:
  let
    failed = map (a: a.message) (builtins.filter (a: !a.assertion) h.config.assertions);
  in
    if failed != [] then
      throw ("Host " + name + " failed assertions:\n" + builtins.concatStringsSep "\n" failed)
    else h.config.system.path.drvPath
) hosts'
nix_eval .#homeConfigurations --apply 'homes: builtins.mapAttrs (_: h: h.activationPackage.drvPath) homes'

system=$(nix eval --impure --raw --expr builtins.currentSystem)
names=$(nix eval --raw --no-update-lock-file ".#checks.$system" \
  --apply 'cs: builtins.concatStringsSep "\n" (builtins.attrNames cs)')
[[ -n "$names" ]] || { echo "No checks for $system" >&2; exit 1; }
mapfile -t checks <<< "$names"
nix build --no-link --keep-going --no-update-lock-file "${checks[@]/#/.#checks.$system.}"

# A throw shows only as the error of an evaluation, which no check can read, so each case of
# tests/rejections.nix is evaluated here on its own and must stop with its message.
# Nix may quote the expected message from the next source line even for an unrelated error.
matches_rejection() {
  awk -v expected="$1" '
    /^[[:space:]]*error:/ { diagnostic = 1; found = 0 }
    diagnostic && !/^[[:space:]]*[0-9]+[|]/ && index($0, expected) { found = 1 }
    END { exit !found }
  ' "$2"
}

rejections=$(nix eval --raw --impure --no-update-lock-file --expr '
  let cases = import ./tests/rejections.nix { };
  in builtins.concatStringsSep "\n" (map (name: name + "\t" + cases.${name}) (builtins.attrNames cases))')
[[ -n "$rejections" ]] || { echo "No rejection cases" >&2; exit 1; }
while IFS=$'\t' read -r name message; do
  if nix eval --raw --impure --no-update-lock-file --expr "import ./tests/rejections.nix { case = \"$name\"; }" \
    </dev/null >/dev/null 2>"$tmp/error" || ! matches_rejection "$message" "$tmp/error"; then
    echo "rejection $name did not stop with its message:" >&2
    cat "$tmp/error" >&2
    exit 1
  fi
done <<< "$rejections"

# The CLI reads every host's plan through scripts/purposes-cli/diagnostics.nix, which no check evaluates.
scripts/purposes.sh graph-options > /dev/null

if [ "${1:-}" = --full ]; then
  # The Darwin fixture has a separate DSL plan which the native checks never build.
  nix_eval .#checks.aarch64-darwin.darwin-home.drvPath
  nix flake check --all-systems --no-build --no-update-lock-file
fi

git diff --check
