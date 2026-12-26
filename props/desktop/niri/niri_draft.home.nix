# 手段: Niri 上で一時 Markdown ファイルの下書きを ng のフローティングウィンドウで開き、
# 保存して閉じた内容をクリップボードへコピーする（Mod+G）。
{ pkgs, ... }:
let
  ng = import ../../editor/ng.nix { inherit pkgs; };
  niri_draft = pkgs.writeShellApplication {
    name = "niri-draft";
    runtimeInputs = [
      ng.package
      pkgs.wl-clipboard
      pkgs.coreutils
    ];
    text = builtins.readFile ./niri_draft.sh;
  };
in
{
  home.packages = [ niri_draft ];
  local.niri_config.niri_draft = [
    {
      binds = [ "Mod+G { spawn \"niri-draft\"; }" ];
      window_rules = [
        ''
          window-rule {
              match app-id=r#"^niri-draft$"#
              open-floating true
              block-out-from "screencast"
          }''
      ];
    }
  ];
}
