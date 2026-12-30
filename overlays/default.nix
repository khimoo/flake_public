# Packages every consumer evaluates the same way: the hosts (hosts/common.nix), the
# devShells (flake.nix) and the test fixtures (tests/). One list keeps a package identical
# wherever it is built.
{ inputs }:
import ./temporary-patches.nix
++ [
  (import ./unstable-packages.nix inputs)
  (import ./neovim-tools.nix inputs)
  (import ./zen-browser-mods.nix inputs)
  (import ./llm-agents.nix inputs)
  (import ./claude-history.nix inputs)
  (import ./pstack-t3.nix inputs)
  (import ./agent-upstreams.nix inputs)
  (import ./claude-code-node.nix)
  (
    _final: prev: {
      memex-vault-skeleton = inputs.memex-nix.packages.${prev.stdenv.hostPlatform.system}.vault-skeleton;
    }
  )
]