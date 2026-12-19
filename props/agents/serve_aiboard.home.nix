# 目的: AI 協業掲示板を動かす。Web UI は 127.0.0.1 で待ち、tailnet の端末からは門番（tailnet_gate）を通して
# http://aiboard.home.arpa/ で開く。門番は use_aiboard を選んだホストだけを通す（docs/howtouse/aiboard.md）。
{
  config,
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
  imports = [ ./aiboard/default.nix ];
  aiboard.server.names = [ tailnet_web.names.serve_aiboard ];
  aiboard.server.port = port;
  local.secrets.serve_aiboard = [
    {
      secret = "aiboard_gemini_api_key";
      path = "${user.home}/.config/aiboard/gemini-api-key";
      mode = "600";
    }
    {
      secret = "vertex_provider";
      path = "${user.home}/.config/aiboard/vertex-provider.yaml";
      mode = "600";
    }
  ];
}
