# 道具: 背景。画像を選ぶ前の既定は単色。
{
  needs = [ "nixos_system" ];
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          startup = [
            [
              "swaybg"
              "-c"
              "#141414"
            ]
          ];
        };
      }
    ];
}
