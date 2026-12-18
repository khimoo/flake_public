# 手段: 放置したときの画面ロックと消灯、スリープ前のロック。自動 suspend は、disable_suspend = True を書く element（stay_awake）があると外す。
# 起動は NixOS のユーザーユニットにする。suspend を外すかどうかが accept で届く値によるので、Niri の起動の寄与では組み立てられない。
{ lib, pkgs }:
{
  needs = [ "nixos_system" ];
  accept =
    {
      disable_suspend ? false,
    }:
    disable_suspend;
  nixos =
    {
      niri,
      swaylock,
      incoming,
    }:
    let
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
      args'' =
        if !(builtins.any (w: w.value) incoming) then args + " timeout 1800 'systemctl suspend'" else args;
    in
    {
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
