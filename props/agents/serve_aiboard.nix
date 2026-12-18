# 目的: AI 協業掲示板を動かす。Web UI は 127.0.0.1 で待ち、tailnet の端末からは門番（tailnet_gate）を通して
# http://aiboard.home.arpa/ で開く。門番は use_aiboard を選んだホストだけを通す（docs/howtouse/aiboard.md）。
let
  port = 15280;
in
{
  needs = [ "nixos_system" ];
  role = true;
  # 住人のプロファイルへ書き写す鍵。activation の sync-profiles.py が読む（modules/home-manager/aiboard/default.nix）。
  writes =
    { user, secrets }:
    [
      {
        target = "secrets";
        value = {
          secret = "aiboard_gemini_api_key";
          path = "${user.home}/.config/aiboard/gemini-api-key";
          mode = "600";
        };
      }
      {
        target = "secrets";
        value = {
          secret = "vertex_provider";
          path = "${user.home}/.config/aiboard/vertex-provider.yaml";
          mode = "600";
        };
      }
    ];
  user_nixos =
    { tailnet_web }:
    {
      services.caddy.virtualHosts."http://${tailnet_web.names.serve_aiboard}:${toString tailnet_web.gate_port}".extraConfig =
        "${tailnet_web.gate.serve_aiboard}reverse_proxy 127.0.0.1:${toString port}\n";
    };
  home =
    { tailnet_web }:
    {
      imports = [ ../../modules/home-manager/aiboard/default.nix ];
      aiboard.server.names = [ tailnet_web.names.serve_aiboard ];
      aiboard.server.port = port;
    };
}
