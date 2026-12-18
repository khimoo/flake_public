# 目的: ローカルの Niri にログインすると、前回のウィンドウ配置（通常のワークスペースとオーバーレイ）から作業を再開する。
{ lib, pkgs }:
let
  # 通常のワークスペースで起動し直さないアプリ。オーバーレイ（niri_overlay）か XDG Autostart がログイン時に起動するもの、
  # 二重に起動すると困る常駐アプリ。並べ直しの対象には残る。
  _SKIP_SPAWN_APPS = [
    "discord"
    "Slack"
    "slack"
    "thunderbird"
    "org.mozilla.Thunderbird"
    "twindesk"
    "org.quickshell"
    "draft"
    "qml-media-pinboard"
    "ng-pin-edit"
    "Bitwarden"
    "bitwarden"
    "lunarclient"
  ];
in
{
  needs = [ "nixos_system" ];
  home =
    { }:
    let
      tool = pkgs.writeShellApplication {
        name = "niri-session-restore";
        runtimeInputs = [ pkgs.python3 ];
        text = (
          "exec python3 ${pkgs.writeText "session-restore.py" (builtins.readFile ../../modules/home-manager/gui/niri/session-restore.py)} \"$@\"\n"
        );
      };
      config = pkgs.writeText "niri-session-restore.json" (
        builtins.toJSON {
          skip_spawn_apps = _SKIP_SPAWN_APPS;
        }
      );
      # systemd.user.services にすると、HM の sd-switch が switch のたびに復元を再実行してしまう。
      unit = pkgs.writeText "niri-session-restore.service" (
        lib.concatStrings [
          ''
            [Unit]
            Description=Restore and save the local Niri session
          ''
          ''
            After=niri.service
            After=kanshi.service
            Requisite=niri.service
            PartOf=niri.service
            ConditionEnvironment=NIRI_SOCKET
          ''
          ''
            [Service]
            UMask=0077
            ExecStart=''
          tool
          "/bin/niri-session-restore --config "
          config
          " run\n"
        ]
      );
    in
    {
      home.packages = [ tool ];
      xdg.configFile."systemd/user/niri-session-restore.service".source = unit;
      xdg.configFile."systemd/user/niri.service.d/30-niri-session-restore.conf".text = ''
        [Unit]
        Wants=niri-session-restore.service
      '';
    };
}
