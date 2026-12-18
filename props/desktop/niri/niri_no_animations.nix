# 手段: Niri のアニメーションを切る。描画と CPU の負荷を減らす。
{
  needs = [ "nixos_system" ];
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          animations = [ "off" ];
        };
      }
    ];
}
