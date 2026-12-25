# 目的: 常駐する Hermes の設定の骨格を固定し、Webapp を tailnet にだけ HTTPS で出す（docs/architecture/hermes-architecture.md）。
# モデルの選択は利用者が CLI・GUI で変えるので、ここでは固定しない。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  webapp_port = 9120;
  tailscale = lib.getExe config.services.tailscale.package;
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
in
{
  # Hermes は /etc/hermes/config.yaml を利用者の config.yaml へキーごとに上書きして読み、ここのキーへの書き込みを拒む
  # （hermes_cli/managed_scope.py）。model.* を入れると /model の変更が次の読み込みで黙って戻るので入れない。
  # 全員が読めるファイルなので秘密は置かない。
  environment.etc."hermes/config.yaml".source = (pkgs.formats.yaml { }).generate "hermes-managed.yaml" {
    # 別のモデルへ自動で切り替えず、利用者が選んだモデルだけを呼ぶ。
    fallback_providers = [ ];
    # 検索と本文取得を Codex の枠から外す。Nix 版には ddgs が入っていないので、鍵なしの Tavily を使う。
    # 鍵なしの Tavily は IP ごとの制限で 429 を返すことがある（2026-12-24、OCI の最初の呼び出しで確認）。
    # keyless_fallback で、失敗した呼び出しだけを Hermes 同梱の鍵なしの輪（exa・parallel・firecrawl・keenable）へ回す。
    web = {
      backend = "tavily";
      search_backend = "tavily";
      extract_backend = "tavily";
      provider_tier.tavily = "free";
      keyless_fallback = true;
    };
    agent.disabled_toolsets = [
      "tts"
      "image_gen"
      "video_gen"
    ];
    stt.enabled = false;
    # aiboard の住人（profiles/aiboard-*）も 1 つの Gateway で動かす。無いと、住人ごとに Gateway が立ち上がって残る。
    gateway.multiplex_profiles = true;
    # nixos-desktop のローカルモデル（use_local_llm が llm.home.arpa を引けるようにする）。
    # 既定のモデルにするかどうかは利用者が hermes model で選ぶ。
    providers.local-qwen4 = {
      name = "Qwen4 35B (local)";
      api = "http://${tailnet_web.names.local_llm}/v1";
      api_key = "local";
      transport = "chat_completions";
      default_model = local_llm.model;
      # Hermes は home.arpa をローカルと見なさず（agent/model_metadata.py の is_local_endpoint）、クラウド向けの 180 秒で
      # 打ち切る。長いプロンプトの読み込みはそれを超えるので、ローカル向けの既定と同じ 900 秒を明示する。
      stale_timeout_seconds = 900;
      # サーバは 131,072 を知らせるが、3 ビット量子化のモデルは長いプロンプトで指示を見失う（docs/howtouse/local-llm.md）。
      models.${local_llm.model}.context_length = 65536;
    };
    # 待ち受けは loopback に限り、tailnet からは下の Tailscale Serve を通す。public_url は tailnet の名前を含むので、
    # 認証の設定と一緒に秘密から Gateway の環境変数で渡す（serve_hermes.home.nix）。渡らなければ Webapp は起動しない。
    webapp = {
      enabled = true;
      host = "127.0.0.1";
      port = webapp_port;
      public_url = "\${HERMES_WEBAPP_PUBLIC_URL}";
    };
  };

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
      ExecStart = "${tailscale} serve --bg --https=443 http://127.0.0.1:${toString webapp_port}";
      ExecStop = "${tailscale} serve --https=443 off";
    };
  };
}
