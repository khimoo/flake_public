# 手段: 常駐する Hermes について、常駐させる側と見張る側（hermes_watch）が同じ値を読む決まりごと。
{ lib }:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
  llm_provider = name: path: models: {
    inherit name;
    api = "http://${tailnet_web.names.local_llm}${path}/v1";
    api_key = "local";
    transport = "chat_completions";
    default_model = builtins.head models;
    # Hermes は home.arpa をローカルと見なさず（agent/model_metadata.py の is_local_endpoint）、クラウド向けの 180 秒で
    # 打ち切る。長いプロンプトの読み込みはそれを超えるので、ローカル向けの既定と同じ 900 秒を明示する。
    stale_timeout_seconds = 900;
    models = lib.genAttrs models (_: {
      inherit (local_llm) context_length;
    });
  };
in
{
  webapp_port = 9120;
  # ユーザーの XDG の設定・状態ディレクトリからの相対パス。
  google_api_key = "hermes-agent/google-api-key";
  backup_dir = "hermes-backup";
  settings = {
    # 別のモデルへ自動で切り替えず、選んだモデルだけを呼ぶ。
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
    # nixos-desktop のモデル（use_local_llm が llm.home.arpa を引けるようにする）。どれを使うかは利用者が選ぶ。
    # local-router の 2 つは、利用者が Colab を起動している間だけ CU を使う。
    providers = {
      local-qwen4 = llm_provider "Qwen4 35B (local)" "" [ local_llm.model ];
      local-router = llm_provider "Glimmer (Colab) / Qwen4" local_llm.router.path [
        local_llm.router.auto_model
        local_llm.router.colab_model
      ];
    };
  };
}
