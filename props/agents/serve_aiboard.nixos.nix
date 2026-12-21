# 目的: AI 協業掲示板を動かす。Web UI は 127.0.0.1 で待ち、tailnet の端末からは門番（tailnet_gate）を通して
# http://aiboard.home.arpa/ で開く。門番は local.tailnet_gate.allow.aiboard に登録されたホストだけを通す（docs/howtouse/aiboard.md）。
{
  config,
  lib,
  ...
}:
let
  port = 15280;
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  allowed = config.local.tailnet_gate.allow.aiboard or [ ];
in
{
  services.caddy.virtualHosts."http://${tailnet_web.names.aiboard}:${toString tailnet_web.gate_port}".extraConfig =
    "${tailnet_web.gate allowed}reverse_proxy 127.0.0.1:${toString port}\n";
}
