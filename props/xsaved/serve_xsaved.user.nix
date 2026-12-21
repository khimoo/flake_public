# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
name: database: web_port: ml_extra:
{
  config,
  lib,
  pkgs,
  inputs,
  host,
  ...
}:
let
  quote = value: "'" + builtins.replaceStrings [ "'" ] [ "'\"'\"'" ] value + "'";
  serve_xsaved = import ./serve_xsaved.nix { inherit inputs pkgs database web_port ml_extra; home = config.users.users.${name}.home; };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  allowed = config.local.tailnet_gate.allow.xsaved or [ ];
  owner = builtins.replaceStrings [ "\"" ] [ "\"\"" ] name;
in
{
  services.postgresql.ensureDatabases = [ serve_xsaved.database ];
  services.postgresql.ensureUsers = [ { inherit name; } ];
  # 所有者では拡張を作れないので、DB とロールの作成後に superuser で流す。
  systemd.services.postgresql-setup.script = lib.mkAfter ''
    psql -tAc ${quote "ALTER DATABASE \"${serve_xsaved.database}\" OWNER TO \"${owner}\""}
    psql -d ${quote serve_xsaved.database} -tAc 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pgroonga'
  '';
  # tailnet の端末からは、門番（tailnet_gate）を通して http://xsaved.home.arpa/ で開く。門番は local.tailnet_gate.allow.xsaved のホストだけを通す。
  services.caddy.virtualHosts."http://${tailnet_web.names.xsaved}:${toString tailnet_web.gate_port}".extraConfig =
    "${tailnet_web.gate allowed}reverse_proxy 127.0.0.1:${toString serve_xsaved.web_port}\n";
}
