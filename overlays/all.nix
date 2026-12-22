# Packages every consumer evaluates the same way: flake.nix (devShells), the host factory
# (lib/configurations.nix) and the test fixtures (tests/). One list keeps a package identical
# wherever it is built.
{ inputs }:
import ./default.nix
++ [
  (import ./unstable-packages.nix inputs)
  (import ./neovim-tools.nix inputs)
  (import ./zen-browser-mods.nix inputs)
  (import ./llm-agents.nix inputs)
  (import ./claude-history.nix inputs)
  (import ./pstack-t3.nix inputs)
  (import ./claude-code-node.nix)
  (
    _final: prev: {
      memex-vault-skeleton = inputs.memex-nix.packages.${prev.stdenv.hostPlatform.system}.vault-skeleton;
    }
  )
]