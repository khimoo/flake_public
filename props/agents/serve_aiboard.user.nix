# 目的: AI 協業掲示板を動かす。Web UI は 127.0.0.1 で待ち、tailnet の端末からは門番（tailnet_gate）を通して
# http://aiboard.home.arpa/ で開く。門番は use_aiboard を選んだホストだけを通す（docs/howtouse/aiboard.md）。
{
  lib,
  selections,
  user,
  ...
}:
let
  port = 15280;
  tailnet_web = import ../network/tailnet_web.nix { inherit lib selections; };
in
{
  services.caddy.virtualHosts."http://${tailnet_web.names.serve_aiboard}:${toString tailnet_web.gate_port}".extraConfig =
    "${tailnet_web.gate.serve_aiboard}reverse_proxy 127.0.0.1:${toString port}\n";
}
