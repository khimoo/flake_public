# 手段: 放置したときの画面ロックと消灯、スリープ前のロック。自動 suspend は電池で動いているときだけ行い、local.swayidle.disable_suspend を書く機能（stay_awake）があると外す。
# 起動は NixOS のユーザーユニットにする。suspend を外すかどうかが NixOS の option で決まるので、Home Manager の Niri の起動の寄与では組み立てられない。
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  niri = import ./niri/niri.nix { inherit inputs pkgs; };
  swaylock = import ./swaylock.nix { };
  lock = swaylock.lock_command;
  off = "niri msg action power-off-monitors";
  # lock ハンドラを置くことで、Vicinae の「Lock Session」など外部ツールが呼ぶ loginctl lock-session でも確実にロックする。
  args =
    (
      (
        (((((" -w timeout 300 '" + lock) + "' timeout 600 '") + off) + "' before-sleep '") + lock)
        + "' lock '"
      )
      + lock
    )
    + "'";
  # swayidle は無操作になるたびに一度しか実行しないので、30 分を過ぎてから AC 電源を抜いても、次に操作して再び放置するまで suspend しない。
  args'' =
    if !config.local.swayidle.disable_suspend then
      args + " timeout 1800 'systemd-ac-power || systemctl suspend'"
    else
      args;
in
{
  options.local.swayidle.disable_suspend = lib.mkOption {
    type = lib.types.bool;
    default = false;
  };
  config = {
    systemd.user.services.swayidle = {
      description = "Idle manager for Wayland";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      path = [
        pkgs.bash
        pkgs.swaylock
        pkgs.systemd
        niri.package
      ];
      unitConfig = {
        ConditionEnvironment = "WAYLAND_DISPLAY";
      };
      serviceConfig = {
        ExecStart = lib.concatStrings [
          (lib.getExe' pkgs.swayidle "swayidle")
          args''
        ];
        Restart = "on-failure";
      };
    };
  };
}
