# 目的: 2-in-1 の PC で、センサーに合わせて Niri の画面を回し、タッチとペンの座標を内蔵の画面に合わせる。
# 内蔵の画面の接続名はホストの値 internal_output。
{
  lib,
  pkgs,
  inputs,
  host,
  ...
}:
let
  niri = import ./niri.nix { inherit inputs pkgs; };
  script_file = pkgs.writeText "niri-rotate.py" (builtins.readFile ./rotate.py);
  helper = pkgs.writeShellApplication {
    name = "niri-rotate";
    runtimeInputs = [
      pkgs.python3
      niri.package
      pkgs.systemd
      pkgs.libnotify
    ];
    text = (
      lib.concatStrings [
        "exec python3 "
        script_file
        " '"
        host.internal_output
        ''
          ' "''${1:-toggle}"
        ''
      ]
    );
  };
in
{
  environment.systemPackages = [
    pkgs.brightnessctl
    helper
  ];
}
