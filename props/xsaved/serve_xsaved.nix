# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
{ lib, pkgs }:
let
  quote = value: "'" + builtins.replaceStrings [ "'" ] [ "'\"'\"'" ] value + "'";
  databaseName =
    value:
    if builtins.match "[a-z_][a-z0-9_]{0,62}" value == null then
      throw "xsaved: invalid database identifier"
    else
      value;
  defaultPort = 8765;
in
{
  needs = [ "nixos_system" ];
  role = true;
  public =
    { xsaved_base }:
    let
      inherit (xsaved_base) values;
      port = values.web_port or defaultPort;
      database = databaseName (values.database or xsaved_base.default_database);
      env = pkgs.callPackage ../../packages/xsaved-env (xsaved_base.env_args // { inherit database; });
    in
    if !builtins.isInt port || port < 1 || port > 65535 then
      throw "xsaved: invalid web port"
    else
      {
        inherit database env;
        web_port = port;
        cli = pkgs.writeShellApplication {
          name = "xsaved";
          runtimeInputs = [
            env
            pkgs.util-linux
          ];
          runtimeEnv = {
            XSAVED_PROJECT_DIR = xsaved_base.project_dir;
            XSAVED_ML_EXTRA = xsaved_base.ml_extra;
            XSAVED_ROLE = "server";
          };
          text = builtins.readFile ../../modules/home-manager/xsaved/xsaved.sh;
        };
        postgresql_extensions = pkgs.postgresql_17.withPackages (ps: [
          ps.pgvector
          ps.pgroonga
        ]);
      };
  # collect_xsaved のホストから、ssh の非対話セッションで rsync を受ける。
  # 取得の途中で collect_xsaved のホストの電源が切れても、約 90 秒で接続を閉じ、DB のトランザクションと rsync のロックを解く。
  nixos =
    { host, roles }:
    let
      # Web UI の名前（xsaved.home.arpa）は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人までにする。
      users = builtins.attrNames (
        lib.filterAttrs (_: lib.elem "serve_xsaved") (roles.hosts.${host.hostname} or { })
      );
    in
    if builtins.length users > 1 then
      throw "xsaved: only one user per host can select serve_xsaved (${builtins.concatStringsSep ", " users})"
    else
      {
        services.postgresql.package = pkgs.postgresql_17;
        services.postgresql.extensions = ps: [
          ps.pgvector
          ps.pgroonga
        ];
      };
  user_nixos =
    {
      user,
      serve_xsaved,
      tailnet_web,
    }:
    let
      inherit (serve_xsaved) database;
      owner = builtins.replaceStrings [ "\"" ] [ "\"\"" ] user.name;
    in
    {
      services.postgresql.ensureDatabases = [ database ];
      services.postgresql.ensureUsers = [ { inherit (user) name; } ];
      # 所有者では拡張を作れないので、DB とロールの作成後に superuser で流す。
      systemd.services.postgresql-setup.script = lib.mkAfter ''
        psql -tAc ${quote "ALTER DATABASE \"${database}\" OWNER TO \"${owner}\""}
        psql -d ${quote database} -tAc 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pgroonga'
      '';
      # tailnet の端末からは、門番（tailnet_gate）を通して http://xsaved.home.arpa/ で開く。門番は use_xsaved を選んだホストだけを通す。
      services.caddy.virtualHosts."http://${tailnet_web.names.serve_xsaved}:${toString tailnet_web.gate_port}".extraConfig =
        "${tailnet_web.gate.serve_xsaved}reverse_proxy 127.0.0.1:${toString serve_xsaved.web_port}\n";
    };
  home =
    { xsaved_base, serve_xsaved }:
    {
      imports = [ ../../modules/home-manager/xsaved/nixos-only.nix ];
      home.packages = [
        serve_xsaved.env
        serve_xsaved.cli
      ];
      # collect_xsaved のホストは、ここにあるロックを取ってから rsync する。最初の送信の前にも要る。
      systemd.user.tmpfiles.rules = [ "d ${xsaved_base.data_dir} 0700 - - -" ];
    };
}
