# 道具: ステータスバー Waybar。/etc/xdg/waybar に既定を置き、Home Manager を使うユーザーには checkout の個人設定を live symlink で渡す。
{ config }:
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    {
      environment.etc."xdg/waybar/config.jsonc".text =
        builtins.readFile ../../../modules/home-manager/gui/waybar/config.jsonc;
      environment.etc."xdg/waybar/style.css".text =
        builtins.readFile ../../../modules/home-manager/gui/waybar/style.css;
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          startup = [ [ "waybar" ] ];
        };
      }
    ];
  home =
    { checkout }:
    {
      xdg.configFile."waybar/config.jsonc".source = config.lib.file.mkOutOfStoreSymlink (
        checkout.root + "/modules/home-manager/gui/waybar/config.jsonc"
      );
      xdg.configFile."waybar/style.css".source = config.lib.file.mkOutOfStoreSymlink (
        checkout.root + "/modules/home-manager/gui/waybar/style.css"
      );
    };
}
