{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  rewriter = import ./rewriter.nix;
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
  claudish = pkgs.callPackage ./claudish {
    inherit plamo-translate;
    url = "http://127.0.0.1:${toString local_llm.port}/v1";
    model = local_llm.gemma_model;
  };
in
{
  # 設定 repo の claude/commands が PATH から呼ぶ。
  home.packages = [
    plamo-translate
    claudish
  ];
  local.claude.settings.translate.hooks = rewriter.claude_hooks {
    inherit claudish;
    plamoTranslate = plamo-translate;
  };
}
