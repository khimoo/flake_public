# 手段: 自分用サーバを経由して外へ出る（クライアントの側。docs/howtouse/home-network.md）。
# サーバまでの ssh の転送を常駐させ、このユーザーのセッションと Firefox / Zen をそこへ向け、直結で動かす without-proxy を入れる。
{
  lib,
  pkgs,
  selections,
  ...
}:
let
  find_home_server = import ./find_home_server.nix { inherit lib selections; };
  outbound_proxy = import ./outbound_proxy.nix { inherit lib; };
  server =
    find_home_server.services.serve_outbound_proxy
      or (throw "use_outbound_proxy: no server runs serve_outbound_proxy");
  settings = {
    "network.proxy.type" = 2;
    "network.proxy.autoconfig_url" = "file://${pkgs.writeText "outbound-proxy.pac" outbound_proxy.pac}";
    "network.proxy.socks_remote_dns" = true;
    # 既定の 30 分では、サーバが短時間だけ再起動したあとも直結のままになる。
    "network.proxy.failover_timeout" = 60;
  };
  environment = outbound_proxy.environment // {
    all_proxy = "http://${outbound_proxy.http}";
    ALL_PROXY = "http://${outbound_proxy.http}";
  };
in
{
  systemd.user.services.outbound-proxy-tunnel = {
    Unit = {
      Description = "自分用サーバを経由する SOCKS5 プロキシ（ssh -D）";
      # つながらない間も、あきらめずに試し続ける。
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = lib.concatStringsSep " " [
        (lib.getExe' pkgs.openssh "ssh")
        "-N"
        "-D ${outbound_proxy.socks}"
        "-o Compression=no"
        "-o ExitOnForwardFailure=yes"
        "-o ServerAliveInterval=15"
        "-o ServerAliveCountMax=3"
        "-o BatchMode=yes"
        server.tailnet
      ];
      Restart = "always";
      RestartSec = 10;
    };
    Install.WantedBy = [ "default.target" ];
  };
  programs.firefox.profiles.default = { inherit settings; };
  programs.zen-browser.profiles.default = { inherit settings; };
  home.sessionVariables = outbound_proxy.environment;
  home.packages = [
    (pkgs.writeShellApplication {
      name = "without-proxy";
      text = ''
        if [ $# -eq 0 ]; then
          echo "usage: without-proxy <command> [args...]" >&2
          exit 2
        fi
        exec env -u http_proxy -u https_proxy -u all_proxy -u no_proxy \
          -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u NO_PROXY "$@"
      '';
    })
    (pkgs.writeShellApplication {
      name = "via-proxy";
      runtimeEnv = environment;
      text = ''
        if [ $# -eq 0 ]; then
          echo "usage: via-proxy <command> [args...]" >&2
          exit 2
        fi
        exec "$@"
      '';
    })
  ];
}
