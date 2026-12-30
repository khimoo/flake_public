# 目的: 常駐する Hermes の返信を、translate_claude と同じ Gemma 4 で読みやすい日本語に書き直す（Claude と Qwen）。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  claudish = pkgs.callPackage ./claudish {
    url = "http://${tailnet_web.names.local_llm}/v1";
    model = local_llm.gemma_model;
  };
in
{
  home.packages = [ claudish ];
  local.claude.settings.translate.hooks =
    (pkgs.callPackage ./reply-hook { inherit claudish; }).claude_hooks;
}
