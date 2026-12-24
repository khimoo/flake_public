# 手段: 自分用サーバの Web UI を、決まった名前（<サービス>.home.arpa）で tailnet の端末に届ける約束ごと。
# 端末のブラウザは自分自身（127.0.0.1）の Caddy に名前で接続し、その Caddy がサーバの門番（tailnet_gate）へ渡す。
# 門番は接続元の端末を tailscale whois で調べ、local.tailnet_gate.allow に登録されたホストだけを通す（docs/architecture/tailnet-web.md）。
{ lib }:
let
  gatePort = 8780;
  auth = "127.0.0.1:8781";
in
{
  gate_port = gatePort;
  inherit auth;
  names = {
    aiboard = "aiboard.home.arpa";
    llm_router = "llm.home.arpa";
    xsaved = "xsaved.home.arpa";
  };
  # 門番の Caddy のサイトに書く、接続元の確かめ方。header_up は、端末が同じ名前の見出しを送ってきても上書きする。
  gate =
    devices:
    let
      allowed = lib.unique (lib.sort lib.lessThan devices);
    in
    "forward_auth ${auth} {\n\turi /check?allow=${builtins.concatStringsSep "," allowed}\n\theader_up X-Tailnet-Peer {remote_host}\n}\n";
}
