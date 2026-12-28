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
  # 上流の flake は version を渡さず、版が 0.0.0 になる。Hermes は版を requires_hermes と比べるので、
  # google などのプラグインを入れられない。版は固定した input の pyproject.toml から読み、lock の更新に追従させる。
  hermes-agent =
    (inputs.hermes-agent.packages.${prev.stdenv.hostPlatform.system}.default.override {
      version = (builtins.fromTOML (builtins.readFile "${inputs.hermes-agent}/pyproject.toml")).project.version;
    }).overrideAttrs
      (old: {
        # Hermes は ~/.hermes/plugins に置いた読み取り専用のプラグインを読み込めない（NousResearch/hermes-agent#158800）。
        # 同梱のプラグインに足すと、すべてのプロファイルが設定なしで読み込む。
        postInstall = (old.postInstall or "") + ''
          plugins=$out/share/hermes-agent/plugins
          bundled=$(readlink -f "$plugins")
          rm "$plugins"
          cp -r "$bundled" "$plugins"
          chmod -R u+w "$plugins"
          cp -r ${../props/agents/hermes-claude-cli} "$plugins/model-providers/claude-cli"
          cp -r ${../props/agents/hermes-proofread} "$plugins/proofread"
        '';
      });
}
