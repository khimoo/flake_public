{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  plamo-translate = pkgs.callPackage ../../projects/plamo-translate { };
in
{
  # 設定 repo の claude/settings.json と claude/commands が PATH から呼ぶ。
  home.packages = [
    plamo-translate
    (pkgs.callPackage ./claudish {
      inherit plamo-translate;
      inherit (local_llm) port;
      model = local_llm.gemma_model;
    })
  ];
}
