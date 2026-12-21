# 手段: AI エージェントが Oracle Cloud（OCI）を操作する `oci-agent` コマンドを入れる。
# OCI のユーザー hermes-agent（コンピュート・ネットワーク・ストレージだけを操作できる）の API キーで動く。
# 鍵と設定は秘密から ~/.config/oci-agent/ に置き、人がブラウザで入る `oci session authenticate` の ~/.oci とは分ける。
{
  config,
  pkgs,
  ...
}:
let
  dir = config.home.homeDirectory + "/.config/oci-agent";
  app = pkgs.writeShellApplication {
    name = "oci-agent";
    runtimeInputs = [ pkgs.oci-cli ];
    runtimeEnv = {
      OCI_CLI_CONFIG_FILE = dir + "/config";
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
      path = dir + "/key.pem";
      mode = "600";
    }
    {
      secret = "oci_hermes_agent_config";
      path = dir + "/config";
      mode = "600";
    }
  ];
}
