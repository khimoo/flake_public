# 目的: このホストのローカルモデルのルーターを、tailnet の端末から http://llm.home.arpa/ で使わせる。
# ルーター自体は 127.0.0.1 で待ち、認証を持たないので、門番（tailnet_gate）が local.tailnet_gate.allow.llm_router の端末だけを通す
# （docs/architecture/tailnet-web.md）。
{
  config,
  lib,
  ...
}:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  llm_router = import ./llm_router.nix { };
  allowed = config.local.tailnet_gate.allow.llm_router or [ ];
in
{
  services.caddy.virtualHosts."http://${tailnet_web.names.llm_router}:${toString tailnet_web.gate_port}".extraConfig =
    "${tailnet_web.gate allowed}reverse_proxy 127.0.0.1:${toString llm_router.port}\n";
}
