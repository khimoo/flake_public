# 目的: 常駐する Hermes の設定の骨格を固定し、Webapp を tailnet にだけ HTTPS で出す（docs/architecture/hermes-architecture.md）。
# モデルの選択は利用者が CLI・GUI で変えるので、ここでは固定しない。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  tailscale = lib.getExe config.services.tailscale.package;
  hermes = import ./hermes.nix { inherit lib; };
in
{
  # Hermes は /etc/hermes/config.yaml を利用者の config.yaml へキーごとに上書きして読み、ここのキーへの書き込みを拒む
  # （hermes_cli/managed_scope.py）。model.* を入れると /model の変更が次の読み込みで黙って戻るので入れない。
  # 全員が読めるファイルなので秘密は置かない。
  environment.etc."hermes/config.yaml".source =
    (pkgs.formats.yaml { }).generate "hermes-managed.yaml"
      (
        hermes.settings
        // {
          agent.disabled_toolsets = [
            "tts"
            "image_gen"
            "video_gen"
          ];
          stt.enabled = false;
          # プラグインを時間で打ち切らない。返信の書き直し（hermes-claudish）は GPU の順番を待ち、設定できる上限の 600 秒を超えることがある。
          # 固まったプラグインは、30 分動きのない会話を止める agent.gateway_timeout が止める。
          plugins.hook_callback_timeout = 0;
          # Claude は Claude Code（プロバイダー claude-cli）だけで動かす。これが無いと、同梱の anthropic が Claude Code のログインを
          # 借りて API を直接呼び、サブスクリプションの枠ではなく追加の料金になる。
          auth.adopt_external_logins = false;
          # aiboard の住人（profiles/aiboard-*）も 1 つの Gateway で動かす。無いと、住人ごとに Gateway が立ち上がって残る。
          gateway.multiplex_profiles = true;
          # 待ち受けは loopback に限り、tailnet からは下の Tailscale Serve を通す。public_url は tailnet の名前を含むので、
          # 認証の設定と一緒に秘密から Gateway の環境変数で渡す（serve_hermes.home.nix）。渡らなければ Webapp は起動しない。
          webapp = {
            enabled = true;
            host = "127.0.0.1";
            port = hermes.webapp_port;
            public_url = "\${HERMES_WEBAPP_PUBLIC_URL}";
          };
        }
      );

  # Funnel ではなく Serve なので、tailnet の端末からしか届かない（Funnel は tailnet-policy.hujson で
  # tag:remote-agent-host にだけ許している）。
  systemd.services.hermes-tailscale-serve = {
    description = "Hermes の Webapp を tailnet に HTTPS で出す";
    after = [ "tailscaled.service" ];
    wants = [ "tailscaled.service" ];
    wantedBy = [ "multi-user.target" ];
    # 起動直後の tailscaled はまだ tailnet に繋がっておらず、serve が失敗する。
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 10;
      ExecStart = "${tailscale} serve --bg --https=443 http://127.0.0.1:${toString hermes.webapp_port}";
      ExecStop = "${tailscale} serve --https=443 off";
    };
  };
}
