# 目的: ユーザーのデスクトップの見た目（暗い配色）。GTK のアプリと portal は dconf の color-scheme を読む。
# 画面の拡大率はコンポジタ（Niri の出力 scale）側で扱うため、二重拡大を避けて text-scaling-factor は 1.0 に固定する。
{ pkgs }:
{
  needs = [ "linux" ];
  home =
    { }:
    let
      interface = {
        color-scheme = "prefer-dark";
        accent-color = "blue";
        text-scaling-factor = 1.0;
        toolkit-accessibility = false;
      };
    in
    {
      dconf.settings = {
        "org/gnome/desktop/interface" = interface;
      };
      # Wayland / GTK / XWayland でリンク上の指マークなど標準のカーソル形状が切り替わるようにする。
      home.pointerCursor = {
        enable = true;
        package = pkgs.adwaita-icon-theme;
        name = "Adwaita";
        size = 24;
        gtk = {
          enable = true;
        };
        x11 = {
          enable = true;
        };
      };
    };
}
