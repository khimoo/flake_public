# 利用目的: WSL（WSLg）の GUI アプリ（ng など）で、fcitx5 と Meltype を使う。
# WSLg は Windows の IME を Linux のアプリに渡さず（microsoft/wslg#9）、Wayland の IME プロトコル（text-input-v3）も持たない。
# fcitx5 を X11 だけで動かし、ng（SDL3）は D-Bus で fcitx5 につなぐ（SDL は text-input-v3 が無いと D-Bus の経路に切り替える）。
# Home Manager の fcitx5-daemon は graphical-session.target で起動するが、WSL ではこの target に到達しないので、
# 同じユニットをログイン時（default.target）に起動する。設計は docs/architecture/wsl.md。
{ pkgs }:
{
  needs = [ "runs_in_wsl" ];
  # WSL の起動時にユーザーの systemd を動かし、ターミナルを開く前に起動したアプリでも日本語を打てるようにする。
  user_nixos =
    { user }:
    {
      users.users.${user.name}.linger = true;
    };
  # XWayland が再起動すると fcitx5 は終了コード 0 で終わるので、on-failure では起こし直されない。
  home =
    { }:
    let
      waitX = pkgs.writeShellApplication {
        name = "fcitx5-wslg-wait-x";
        runtimeInputs = [
          pkgs.xset
          pkgs.coreutils
        ];
        text = builtins.readFile ../../../modules/home-manager/gui/fcitx5-wslg/wait-x.sh;
      };
      screenWatch = pkgs.writeShellApplication {
        name = "fcitx5-wslg-screen-watch";
        runtimeInputs = [
          pkgs.xrandr
          pkgs.coreutils
          pkgs.systemd
        ];
        text = builtins.readFile ../../../modules/home-manager/gui/fcitx5-wslg/screen-watch.sh;
      };
    in
    {
      # fcitx5 の Wayland モジュールは WSLg で接続が切れて fcitx5 ごと落ちるので読み込まない（--disable=wayland,waylandim と同じ）。
      i18n.inputMethod.fcitx5.settings.globalOptions = {
        "Behavior/DisabledAddons" = {
          "0" = "wayland";
          "1" = "waylandim";
        };
      };
      systemd.user.services.fcitx5-daemon.Install.WantedBy = [ "default.target" ];
      systemd.user.services.fcitx5-daemon.Service.ExecStartPre = "${waitX}/bin/fcitx5-wslg-wait-x";
      # ユーザーの systemd はシェルの環境変数を持たない。XMODIFIERS が無いと XIM を登録しない。
      systemd.user.services.fcitx5-daemon.Service.Environment = [
        "DISPLAY=:0"
        "XMODIFIERS=@im=fcitx"
      ];
      systemd.user.services.fcitx5-screen-watch = {
        Unit = {
          Description = "Restart fcitx5 when the WSLg screen layout changes";
          After = [ "fcitx5-daemon.service" ];
        };
        Service = {
          ExecStart = "${screenWatch}/bin/fcitx5-wslg-screen-watch";
          Restart = "always";
          RestartSec = 5;
        };
        Install = {
          WantedBy = [ "default.target" ];
        };
      };
    };
}
