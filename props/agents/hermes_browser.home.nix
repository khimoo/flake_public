# 目的: Hermes が操作する専用のブラウザを、呼ばれたときにこの PC の画面に開く（ブラウザを開く側）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  browser = import ./hermes_browser.nix { };
  port = toString browser.port;
  unit = "hermes-browser.service";
  connect = pkgs.writeShellApplication {
    name = browser.connect;
    runtimeInputs = [
      pkgs.coreutils
      pkgs.socat
      pkgs.systemd
    ];
    text = ''
      ready() { socat -u OPEN:/dev/null TCP:127.0.0.1:${port} 2>/dev/null; }

      # Brave は自分をサービスの外の scope に移すので、サービスを止めても窓が残る。そのときに start すると窓が増える。
      ready || systemctl --user start ${unit}
      for _ in $(seq 100); do
        if ready; then
          exec socat - TCP:127.0.0.1:${port}
        fi
        sleep 0.1
      done
      echo "ブラウザが開かない: journalctl --user -u ${unit}" >&2
      exit 1
    '';
  };
in
{
  home.packages = [ connect ];

  systemd.user.services.hermes-browser = {
    Unit.Description = "Hermes が操作するブラウザ";
    Service.ExecStart = lib.escapeShellArgs [
      (lib.getExe config.programs.brave.finalPackage)
      # Chromium 136 以降は、普段のプロファイルではこのポートを開かない。
      "--remote-debugging-port=${port}"
      "--user-data-dir=${config.xdg.dataHome}/hermes-browser"
      "--no-first-run"
      "--no-default-browser-check"
    ];
  };

  # サイトへのログインは、人がこの窓でする。
  xdg.desktopEntries.hermes-browser = {
    name = "Hermes のブラウザ";
    exec = "systemctl --user start ${unit}";
    icon = "brave-browser";
    categories = [ "Network" ];
  };
}
