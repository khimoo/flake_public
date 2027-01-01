# 手段: Steam が書き戻す設定ファイルに、宣言した値を Steam の終了後に書く。
{ inputs, ... }:
{
  imports = [ inputs.steam-config-nix.homeModules.default ];
}
