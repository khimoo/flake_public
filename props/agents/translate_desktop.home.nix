# 目的: 画面の一部、またはコピーした文章や画像を、PLaMo で訳して読む。
{ pkgs, ... }:
{
  home.packages = [ (pkgs.callPackage ../../projects/plamo-lens { }) ];
  # ハブと niri-session-restore は .desktop から起動コマンドを探す。
  xdg.desktopEntries.plamo-paste = {
    name = "PLaMo 翻訳";
    exec = "plamo-paste";
    icon = "preferences-desktop-locale";
    categories = [ "Utility" ];
  };
  local.niri_config.translate_desktop = [
    {
      binds = [ "Mod+T repeat=false { spawn \"plamo-lens\"; }" ];
      window_rules = [
        # 翻訳は十数秒かかる。その間の作業からフォーカスを奪わない。
        ''
          window-rule {
              match app-id="^plamo-lens$"
              open-floating true
              open-focused false
          }''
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
