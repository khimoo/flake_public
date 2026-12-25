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
  local.secrets.serve_aiboard = map
    (
      { secret, name }:
      {
        inherit secret;
        # nixos-oci に自宅の秘密（secrets.yaml）を読ませないよう、ファイルを分ける（.sops.yaml）。
        file = "secrets/aiboard.yaml";
        path = "${config.home.homeDirectory}/.config/aiboard/${name}";
      }
    )
    [
      {
        secret = "gemini_api_key";
        name = "gemini-api-key";
      }
      {
        secret = "vertex_provider";
        name = "vertex-provider.yaml";
      }
      # Vertex AI だけを使えるサービスアカウントの鍵。vertex_provider の key_cmd が読む。
      {
        secret = "vertex_service_account";
        name = "vertex-service-account.json";
      }
    ];
}
