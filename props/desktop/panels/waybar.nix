# 道具: ステータスバー Waybar。/etc/xdg/waybar に既定を置き、Home Manager を使うユーザーには checkout の個人設定を live symlink で渡す。
{ config }:
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    {
      environment.etc."xdg/waybar/config.jsonc".text =
        builtins.readFile ./waybar/config.jsonc;
      environment.etc."xdg/waybar/style.css".text =
        builtins.readFile ./waybar/style.css;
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
        checkout.root + "/props/desktop/panels/waybar/config.jsonc"
      );
      xdg.configFile."waybar/style.css".source = config.lib.file.mkOutOfStoreSymlink (
        checkout.root + "/props/desktop/panels/waybar/style.css"
      );
    };
}
