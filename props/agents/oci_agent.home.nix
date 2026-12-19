# 手段: AI エージェントが Oracle Cloud（OCI）を操作する `oci-agent` コマンドを入れる。
# OCI のユーザー hermes-agent（コンピュート・ネットワーク・ストレージだけを操作できる）の API キーで動く。
# 鍵と設定は秘密から ~/.config/oci-agent/ に置き、人がブラウザで入る `oci session authenticate` の ~/.oci とは分ける。
{
  config,
  pkgs,
  user,
  ...
}:
let
  _dir =
    { user }:
    user.home + "/.config/oci-agent";
  app = pkgs.writeShellApplication {
    name = "oci-agent";
    runtimeInputs = [ pkgs.oci-cli ];
    runtimeEnv = {
      OCI_CLI_CONFIG_FILE = _dir { user = user; } + "/config";
      OCI_CLI_PROFILE = "DEFAULT";
      SUPPRESS_LABEL_WARNING = "True";
    };
    text = ''
      exec oci "$@"
    '';
  };
in
{
  home.packages = [ app ];
  local.secrets.oci_agent = [
    {
      secret = "oci_hermes_agent_api_key";
      path = _dir { user = user; } + "/key.pem";
      mode = "600";
    }
    {
      secret = "oci_hermes_agent_config";
      path = _dir { user = user; } + "/config";
      mode = "600";
    }
  ];
}
