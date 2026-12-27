# 目的: service_host(local_llm) のモデルを、このホストから http://llm.home.arpa/v1 で使う。動かすホスト自身も同じ名前で使える。
# 名前は自分自身へ向け、手元の Caddy がモデルを動かすホストの門番へ渡す。門番は use_local_llm を選んだホストだけを通す。
server:
{ lib, ... }:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  name = tailnet_web.names.local_llm;
in
{
  networking.hosts."127.0.0.1" = [ name ];
  networking.hosts."::1" = [ name ];
  services.caddy.enable = true;
  services.caddy.openFirewall = false;
  services.caddy.virtualHosts.${"http://" + name} = {
    listenAddresses = [
      "127.0.0.1"
      "[::1]"
    ];
    extraConfig = "reverse_proxy ${server}:${toString tailnet_web.gate_port}\n";
  };
}
