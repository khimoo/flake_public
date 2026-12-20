# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
# collect_xsaved のホストから、ssh の非対話セッションで rsync を受ける。
# 取得の途中で collect_xsaved のホストの電源が切れても、約 90 秒で接続を閉じ、DB のトランザクションと rsync のロックを解く。
{
  lib,
  pkgs,
  host,
  selections,
  ...
}:
let
  # Web UI の名前（xsaved.home.arpa）は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人までにする。
  users = builtins.attrNames (
    lib.filterAttrs (_: lib.elem "serve_xsaved") (selections.${host.hostname}.users or { })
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
  }
