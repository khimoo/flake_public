# 手段: Niri のペンタブレット（液タブ）の入力座標を、事実 tablet_output で指定した画面に合わせる。
tablet_output:
{ ... }:
{
  local.niri_config.niri_tablet_output = [
    {
      input = [
        "tablet {\n        map-to-output \"${tablet_output}\"\n    }"
      ];
    }
  ];
}
