# 手段: 自分用サーバの xsaved の検索画面を、このホストのブラウザから http://xsaved.home.arpa/ で開く（クライアントの側。docs/howtouse/xsaved.md）。
# 名前は自分自身へ向け、手元の Caddy が xsaved を動かすホストの門番へ渡す。門番は use_xsaved を選んだホストだけを通す。
{
  needs = [ "nixos_system" ];
  role = true;
  user_nixos =
    { find_home_server, tailnet_web }:
    if !(find_home_server.services ? serve_xsaved) then
      builtins.throw "use_xsaved: no server runs serve_xsaved"
    else
      let
        name = tailnet_web.names.serve_xsaved;
        server = find_home_server.services.serve_xsaved.host;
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
      };
}
