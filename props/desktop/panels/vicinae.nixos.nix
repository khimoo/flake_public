# Home Manager を使わないユーザーも同じデーモンを使うため、ユニットは NixOS に置く。
{ lib, pkgs, ... }:
{
  systemd.user.services.vicinae = {
    description = "Vicinae server daemon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    # enableDefaultPath = true のままだと NixOS が coreutils 等だけの PATH を Environment= に差し込み、
    # セッション本来の PATH（/etc/profiles/per-user/<user>/bin 等）を上書きしてしまう。
    # zen-beta のように .desktop の Exec= にコマンド名だけを書くアプリを起動できるよう無効化する。
    enableDefaultPath = false;
    unitConfig = {
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    serviceConfig = {
      ExecStart = "${lib.getExe' pkgs.vicinae "vicinae"} server";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
