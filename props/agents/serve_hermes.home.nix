# 目的: 常駐する Hermes（local_hermes.home.nix）に、秘密から Webapp の設定と Google の API キーを渡す
# （docs/architecture/hermes-architecture.md）。~/.hermes は Hermes も書き換えるので、.env は GOOGLE_API_KEY の行だけを書く。
{ config, lib, ... }:
let
  hermes = import ./hermes.nix { inherit lib; };
  google_api_key = "${config.xdg.configHome}/${hermes.google_api_key}";
  webapp_env = "${config.xdg.configHome}/hermes-agent/webapp.env";
in
{
  imports = [ ./local_hermes.home.nix ];

  local.secrets.serve_hermes = [
    {
      secret = "gemini_api_key";
      file = "secrets/hermes.yaml";
      path = google_api_key;
    }
    # Webapp のアドレス（tailnet の名前を含む）と、ログインのユーザー名・パスワードのハッシュ・セッションの鍵。
    {
      secret = "webapp_env";
      file = "secrets/hermes.yaml";
      path = webapp_env;
    }
  ];

  # Gateway の環境変数では、端末で動かす hermes に届かない。/etc/hermes/.env（managed scope）では、
  # aiboard の住人が動かすコマンドの環境変数にも入る。
  home.activation.hermesGoogleKey = lib.hm.dag.entryAfter [ "secrets" ] ''
    if [ -z "''${DRY_RUN_CMD:-}" ]; then
      (
        umask 077
        env_file=${lib.escapeShellArg "${config.home.homeDirectory}/.hermes/.env"}
        mkdir -p "$(dirname "$env_file")"
        touch "$env_file"
        next=$(mktemp "$env_file.XXXXXX")
        trap 'rm -f -- "$next"' EXIT
        {
          printf 'GOOGLE_API_KEY=%s\n' "$(<${lib.escapeShellArg google_api_key})"
          sed '/^GOOGLE_API_KEY=/d' "$env_file"
        } > "$next"
        cmp -s -- "$next" "$env_file" || mv -- "$next" "$env_file"
      )
    fi
  '';

  systemd.user.services.hermes-agent.Service.EnvironmentFile = webapp_env;
}
