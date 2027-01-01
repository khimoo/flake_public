# 利用目的: WSL（WSLg）の GUI アプリ（ng など）で、fcitx5 と Meltype を使う。
# WSLg は Windows の IME を Linux のアプリに渡さず（microsoft/wslg#9）、Wayland の IME プロトコル（text-input-v3）も持たない。
# fcitx5 を X11 だけで動かし、ng（SDL3）は D-Bus で fcitx5 につなぐ（SDL は text-input-v3 が無いと D-Bus の経路に切り替える）。
# kitty は X11 で動かし、IBus 互換の D-Bus でつなぐ。Electron のアプリは X11 で動かし、XIM でつなぐ（gui_ime_on_x11）。
# Home Manager の fcitx5-daemon は graphical-session.target で起動するが、WSL ではこの target に到達しないので、
# 同じユニットをログイン時（default.target）に起動する。設計は docs/architecture/wsl.md。
# 規則が linger を有効にするのは、WSL の起動時にユーザーの systemd を動かし、ターミナルを開く前に起動したアプリでも日本語を打てるようにするため。
# XWayland が再起動すると fcitx5 は終了コード 0 で終わるので、on-failure では起こし直されない。
{ lib, pkgs, ... }:
let
  waitX = pkgs.writeShellApplication {
    name = "fcitx5-wslg-wait-x";
    runtimeInputs = [
      pkgs.xset
      pkgs.coreutils
    ];
    text = builtins.readFile ./fcitx5-wslg/wait-x.sh;
  };
  # Windows のスタートメニューから起動した kitty は、Home Manager の環境変数を受け取らない。
  kitty = pkgs.runCommand "kitty-ime-on-x11" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
    makeWrapper ${lib.getExe pkgs.kitty} $out/bin/kitty --inherit-argv0 --set-default GLFW_IM_MODULE ibus
  '';
  screenWatch = pkgs.writeShellApplication {
    name = "fcitx5-wslg-screen-watch";
    runtimeInputs = [
      pkgs.xrandr
      pkgs.coreutils
      pkgs.systemd
    ];
    text = builtins.readFile ./fcitx5-wslg/screen-watch.sh;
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
  # kitty.conf の globinclude が読む。
  xdg.configFile."kitty/features/ime_on_x11.conf".text = "linux_display_server x11\n";
  home.packages = [ (lib.hiPrio kitty) ];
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
}
