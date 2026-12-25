# 目的: このホストのローカルモデル（PolyStrata）と、その手前のルーター（llm_router）を、tailnet の端末から http://llm.home.arpa/v1 と
# http://llm.home.arpa/router/v1 で使わせる。
# どちらも 127.0.0.1 で待ち、認証を持たないので、門番（tailnet_gate）が local.tailnet_gate.allow.local_llm の端末だけを通す
# （docs/architecture/tailnet-web.md）。
{
  config,
  lib,
  ...
}:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
  allowed = config.local.tailnet_gate.allow.local_llm or [ ];
in
{
  # /unload などの管理用の経路と、Colab のアドレスを返すルーターの /health は出さない。
  # PolyStrata は Host が自分の待ち受け先でない要求を 403 で拒むので、書き換えて渡す。
  services.caddy.virtualHosts."http://${tailnet_web.names.local_llm}:${toString tailnet_web.gate_port}".extraConfig =
    ''
      ${tailnet_web.gate allowed}
      @api path /v1/chat/completions /v1/models
      handle @api {
        reverse_proxy 127.0.0.1:${toString local_llm.port} {
          header_up Host {upstream_hostport}
        }
      }
      @router path ${local_llm.router.path}/v1/chat/completions ${local_llm.router.path}/v1/models
      handle @router {
        uri strip_prefix ${local_llm.router.path}
        reverse_proxy 127.0.0.1:${toString local_llm.router.port}
      }
      handle {
        respond 404
      }
    '';
}
