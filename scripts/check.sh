#!/usr/bin/env bash
# Run from any directory. This never switches a system or a home generation.
#
#   check.sh          every host's assertions and package set, every home, every check of this system,
#                     the purposes CLI on the real hosts, and the whitespace of the diff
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

# The CLI reads every host's plan through scripts/purposes-cli/diagnostics.nix, which no check evaluates.
scripts/purposes.sh graph-options > /dev/null

if [ "${1:-}" = --full ]; then
  nix flake check --all-systems --no-build --no-update-lock-file
fi

git diff --check
