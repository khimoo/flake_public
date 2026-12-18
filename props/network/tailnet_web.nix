# 手段: 自分用サーバの Web UI を、決まった名前（<サービス>.home.arpa）で tailnet の端末に届ける約束ごと。
# 端末のブラウザは自分自身（127.0.0.1）の Caddy に名前で接続し、その Caddy がサーバの門番（tailnet_gate）へ渡す。
# 門番は接続元の端末を tailscale whois で調べ、use_* を選んだホストだけを通す（docs/architecture/tailnet-web.md）。
# サーバの側と端末の側が同じ値を使うので、ここにまとめて置く。値だけを持ち、設定は出さない。
{ lib }:
let
  gatePort = 8780;
  auth = "127.0.0.1:8781";
  # serve_* と、それを使う端末が選ぶ use_*、ブラウザで開く名前。
  services = {
    serve_aiboard = {
      use = "use_aiboard";
      name = "aiboard.home.arpa";
    };
    serve_xsaved = {
      use = "use_xsaved";
      name = "xsaved.home.arpa";
    };
  };
in
{
  public =
    { roles }:
    {
      gate_port = gatePort;
      inherit auth;
      names = builtins.mapAttrs (_: service: service.name) services;
      # 門番の Caddy のサイトに書く、接続元の確かめ方。header_up は、端末が同じ名前の見出しを送ってきても上書きする。
      gate = builtins.mapAttrs (
        _: service:
        let
          devices = builtins.attrNames (
            lib.filterAttrs (_: users: lib.any (lib.elem service.use) (builtins.attrValues users)) roles.hosts
          );
        in
        "forward_auth ${auth} {\n\turi /check?allow=${builtins.concatStringsSep "," devices}\n\theader_up X-Tailnet-Peer {remote_host}\n}\n"
      ) services;
    };
}
