# 手段: GitHub App の秘密鍵から、対象リポジトリ限定の 1 時間自動失効トークンを発行する（gh-oneshot-token）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  key_path = config.home.homeDirectory + "/.config/gh-oneshot/app-key.pem";
  app = pkgs.writeShellApplication {
    name = "gh-oneshot-token";
    runtimeInputs = [
      pkgs.python3
      pkgs.openssl
    ];
    runtimeEnv = {
      GH_ONESHOT_APP_ID = toString config.local.owner.gh_oneshot_app_id;
      GH_ONESHOT_INSTALLATION_ID = toString config.local.owner.gh_oneshot_installation_id;
      GH_ONESHOT_PRIVATE_KEY = key_path;
    };
    text = (
      lib.concatStrings [
        "exec python3 \""
        "${./gh-oneshot-token.py}"
        ''
          " "$@"
        ''
      ]
    );
  };
in
{
  home.packages = [ app ];
  local.secrets.gh_oneshot_token = [
    {
      secret = "gh_oneshot_app_key";
      path = config.home.homeDirectory + "/.config/gh-oneshot/app-key.pem";
      mode = "600";
    }
  ];
}
