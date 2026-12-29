# 目的: 常駐する Hermes の返信を、translate_claude と同じ Gemma 4 で読みやすい日本語に書き直す（Claude と Qwen）。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  rewriter = import ./rewriter.nix;
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
  claudish = pkgs.callPackage ./claudish {
    inherit plamo-translate;
    url = "http://${tailnet_web.names.local_llm}/v1";
    model = local_llm.gemma_model;
  };
in
{
  # 設定 repo の claude/commands と、Hermes のプラグイン（hermes-claudish）が PATH から呼ぶ。
  home.packages = [
    plamo-translate
    claudish
  ];
  local.claude.settings.translate.hooks = rewriter.claude_hooks {
    inherit claudish;
    plamoTranslate = plamo-translate;
  };
}
