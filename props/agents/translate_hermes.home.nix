# 目的: 常駐する Hermes が Claude で答えるとき、返信を translate_claude と同じ Gemma 4 で平易な日本語に書き直す。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
in
{
  # 設定 repo の claude/settings.json と claude/commands が PATH から呼ぶ。
  home.packages = [
    plamo-translate
    (pkgs.callPackage ./claudish {
      inherit plamo-translate;
      url = "http://${tailnet_web.names.local_llm}/v1";
      model = local_llm.gemma_model;
    })
  ];
}
