# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
{
  lib,
  pkgs,
  ...
}:
{
  # Web UI の名前（xsaved.home.arpa）は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人までにする。
  # serve_xsaved(m, u) が nixos.local.xsaved.owner(m) = u を要求し、2 人が選ぶと purposes の等式衝突で止まる。
  options.local.xsaved.owner = lib.mkOption {
    type = lib.types.str;
    description = "このホストで serve_xsaved を実行するアカウント名";
  };

  config = {
    services.postgresql.package = pkgs.postgresql_17;
    services.postgresql.extensions = ps: [
      ps.pgvector
      ps.pgroonga
    ];
  };
}
