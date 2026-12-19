# 手段: Niri のアニメーションを切る。描画と CPU の負荷を減らす。
{ ... }:
{
  local.niri_config.niri_no_animations = [
    {
      animations = [ "off" ];
    }
  ];
}
