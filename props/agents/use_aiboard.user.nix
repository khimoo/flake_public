# 目的: 自分用サーバの AI 協業掲示板を、このホストのブラウザから http://aiboard.home.arpa/ で開く（docs/howtouse/aiboard.md）。
# 名前は自分自身へ向け、手元の Caddy が掲示板を動かすホストの門番へ渡す。門番は use_aiboard を選んだホストだけを通す。
{
  lib,
  selections,
  user,
  ...
}:
let
  find_home_server = import ../network/find_home_server.nix { inherit lib selections; };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib selections; };
in
if !(find_home_server.services ? serve_aiboard) then
  builtins.throw "use_aiboard: no server runs serve_aiboard"
else
  let
    name = tailnet_web.names.serve_aiboard;
    server = find_home_server.services.serve_aiboard.host;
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
