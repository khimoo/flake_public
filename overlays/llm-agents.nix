inputs: final: prev: {
  inherit (inputs.llm-agents.packages.${prev.stdenv.hostPlatform.system})
    claude-code
    codex
    antigravity-cli
    hermes-desktop
    t3code
    t3code-desktop
    pi
    ;
  # upstream main を flake input として固定したもの（flake.nix の hermes-agent）。
  hermes-agent = inputs.hermes-agent.packages.${prev.stdenv.hostPlatform.system}.default;
}
