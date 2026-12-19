# 手段: 現在のワークスペースにあるフローティングウィンドウを一括で隠す／呼び戻す。
# 名前付きワークスペースを常駐させず、一番下の空の動的ワークスペースへ退避するため、戻すと退避先が自動で消える。
{ ... }:
{
  local.niri_config.niri_floating_toggle = [
    {
      binds = [ "Mod+Ctrl+V { spawn \"niri-toggle-floating\"; }" ];
    }
  ];
}
