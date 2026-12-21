# 目的: AI 協業掲示板を動かす。Web UI は 127.0.0.1 で待ち、tailnet の端末からは門番（tailnet_gate）を通して
# http://aiboard.home.arpa/ で開く。門番は use_aiboard を選んだホストだけを通す（docs/howtouse/aiboard.md）。
{
  lib,
  config,
  ...
}:
let
  port = 15280;
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
in
{
  imports = [ ./aiboard/default.nix ];
  aiboard.server.names = [ tailnet_web.names.aiboard ];
  aiboard.server.port = port;
  local.secrets.serve_aiboard = [
    {
      secret = "aiboard_gemini_api_key";
      path = "${config.home.homeDirectory}/.config/aiboard/gemini-api-key";
      mode = "600";
    }
    {
      secret = "vertex_provider";
      path = "${config.home.homeDirectory}/.config/aiboard/vertex-provider.yaml";
      mode = "600";
    }
  ];
}
