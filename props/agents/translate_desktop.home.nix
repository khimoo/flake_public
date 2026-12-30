# 目的: コピーした文章や画像を、PLaMo で訳して読む。
{ pkgs, ... }:
{
  home.packages = [ (import ./plamo.nix { inherit pkgs; }).translate ];
  # ハブと niri-session-restore は .desktop から起動コマンドを探す。
  xdg.desktopEntries.plamo-paste = {
    name = "PLaMo 翻訳";
    exec = "plamo-paste";
    icon = "preferences-desktop-locale";
    categories = [ "Utility" ];
  };
  local.niri_config.translate_desktop = [
    {
      window_rules = [
        # 貼り付けたメールやチャットを、画面共有に映さない。
        ''
          window-rule {
              match app-id="^plamo-paste$"
              block-out-from "screencast"
          }''
      ];
    }
  ];
}
