# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
{
  inputs,
  pkgs,
  user,
}:
let
  databaseName =
    value:
    if builtins.match "[a-z_][a-z0-9_]{0,62}" value == null then
      throw "xsaved: invalid database identifier"
    else
      value;
  defaultPort = 8765;
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs user; };
in
let
  inherit (xsaved_base) values;
  port = values.web_port or defaultPort;
  database = databaseName (values.database or xsaved_base.default_database);
  env = pkgs.callPackage ./xsaved-env (xsaved_base.env_args // { inherit database; });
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
      text = builtins.readFile ./xsaved.sh;
    };
    postgresql_extensions = pkgs.postgresql_17.withPackages (ps: [
      ps.pgvector
      ps.pgroonga
    ]);
  }
