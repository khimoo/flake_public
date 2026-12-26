# 手段: fcitx5 のウィンドウ（設定画面など）を Niri でフローティングにする。
{ ... }:
{
  local.niri_config.niri_japanese_input = [
    {
      window_rules = [
        ''
          window-rule {
              match app-id=r#"^(org[.]fcitx[.]|fcitx5)"#
              open-floating true
          }''
      ];
    }
  ];
}
