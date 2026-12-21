# 道具: ステータスバー Waybar。/etc/xdg/waybar に既定を置き、Home Manager を使うユーザーには checkout の個人設定を live symlink で渡す。
{
  config,
  lib,
  ...
}:
let
  checkout = import ../../editor/checkout.nix { home = config.home.homeDirectory; };
in
{
  xdg.configFile."waybar/config.jsonc".source = config.lib.file.mkOutOfStoreSymlink (
    checkout.root + "/props/desktop/panels/waybar/config.jsonc"
  );
  xdg.configFile."waybar/style.css".source = config.lib.file.mkOutOfStoreSymlink (
    checkout.root + "/props/desktop/panels/waybar/style.css"
  );
  local.niri_config.waybar = [
    {
      startup = [ [ "waybar" ] ];
    }
  ];
}
