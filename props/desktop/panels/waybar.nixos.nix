# 道具: ステータスバー Waybar。/etc/xdg/waybar に既定を置き、Home Manager を使うユーザーには checkout の個人設定を live symlink で渡す。
{ config, ... }:
{
  environment.etc."xdg/waybar/config.jsonc".text = builtins.readFile ./waybar/config.jsonc;
  environment.etc."xdg/waybar/style.css".text = builtins.readFile ./waybar/style.css;
}
