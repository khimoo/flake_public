# 目的: xsaved の検索の Web UI を常駐させ、初回の起動待ちをなくす（専用サーバ向け）。
{ pkgs }:
{
  home =
    { serve_xsaved, failure_notify }:
    let
      port = serve_xsaved.web_port;
      cli_exe = "${serve_xsaved.cli}/bin/xsaved";
    in
    {
      systemd.user.services.xsaved-web-server = {
        Unit = {
          Description = "保存したツイートの検索のサーバー";
          OnFailure = failure_notify.on_failure;
        };
        Service = {
          # OS の postgresql より先にユーザーセッションが立ち上がってもソケット待ちで失敗しないようにする。
          ExecStartPre = pkgs.writeShellScript "xsaved-web-wait-pg" ''
            for _ in $(seq 1 60); do [ -S /run/postgresql/.s.PGSQL.5432 ] && exit 0; sleep 1; done
            exit 1
          '';
          ExecStart = "${cli_exe} serve --port ${toString port} --preload";
          TimeoutStartSec = "5min";
          Restart = "on-failure";
          RestartSec = "5s";
        };
        Install = {
          WantedBy = [ "default.target" ];
        };
      };
    };
}
