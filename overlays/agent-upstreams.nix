inputs: final: _prev: {
  # 名前は、設定 repo のリンクが指すディレクトリ名（external/<名前>）。
  agent-upstreams = final.linkFarm "agent-upstreams" (
    final.lib.genAttrs [
      "awesome-claude-output-styles"
      "fxtwitter-skill"
      "meta-harness"
      "tsuzuri"
      "yomiyasu"
    ] (name: inputs.${name})
  );
}
