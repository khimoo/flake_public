{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
in
{
  # 設定 repo の claude/settings.json と claude/commands が PATH から呼ぶ。
  home.packages = [
    plamo-translate
    (pkgs.callPackage ./claudish {
      inherit plamo-translate;
      url = "http://127.0.0.1:${toString local_llm.port}/v1";
      model = local_llm.gemma_model;
    })
  ];
}
