# 手段: 現在のワークスペースにあるフローティングウィンドウを一括で隠す／呼び戻す。
# 名前付きワークスペースを常駐させず、一番下の空の動的ワークスペースへ退避するため、戻すと退避先が自動で消える。
{ pkgs }:
{
  needs = [ "nixos_system" ];
  nixos =
    { niri }:
    let
      script_file = pkgs.writeText "niri-toggle-floating.py" (
        (builtins.readFile ../../../modules/home-manager/gui/niri/toggle-floating.py)
      );
      helper = pkgs.writeShellApplication {
        name = "niri-toggle-floating";
        runtimeInputs = [
          pkgs.python3
          niri.package
        ];
        text = ("exec python3 ${script_file} \"$@\"\n");
      };
    in
    {
      environment.systemPackages = [ helper ];
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          binds = [ "Mod+Ctrl+V { spawn \"niri-toggle-floating\"; }" ];
        };
      }
    ];
}
