# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
database: web_port: ml_extra:
{
  config,
  pkgs,
  inputs,
  ...
}:
let
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs database web_port ml_extra; home = config.home.homeDirectory; };
  serve_xsaved = import ./serve_xsaved.nix { inherit inputs pkgs database web_port ml_extra; home = config.home.homeDirectory; };
in
{
  imports = [ ./nixos-only.nix ];
  home.packages = [
    serve_xsaved.env
    serve_xsaved.cli
  ];
  # collect_xsaved のホストは、ここにあるロックを取ってから rsync する。最初の送信の前にも要る。
  systemd.user.tmpfiles.rules = [ "d ${xsaved_base.data_dir} 0700 - - -" ];
}
