{ lib }:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
  rewriter = import ./rewriter.nix;
  provider_entry =
    {
      name,
      baseUrl,
      models,
      defaultModel ? builtins.head (lib.attrNames models),
    }:
    {
      inherit name;
      api = baseUrl;
      api_key = "local";
      transport = "chat_completions";
      default_model = defaultModel;
      # Hermes は home.arpa をローカルと見なさず（agent/model_metadata.py の is_local_endpoint）、クラウド向けの 180 秒で
      # 打ち切る。長いプロンプトの読み込みはそれを超えるので、ローカル向けの既定と同じ 900 秒を明示する。
      stale_timeout_seconds = 900;
      models = lib.mapAttrs (_: model: { context_length = model.contextWindow; }) models;
    };
  server = "http://${tailnet_web.names.local_llm}";
  home_models =
    ids:
    lib.genAttrs ids (_: {
      contextWindow = local_llm.context_length;
    });
  home_providers = {
    local-qwen4 = provider_entry {
      name = "Qwen4 35B (local)";
      baseUrl = "${server}/v1";
      models = home_models [ local_llm.model ];
    };
    local-router = provider_entry {
      name = "Glimmer (Colab) / Qwen4";
      baseUrl = "${server}${local_llm.router.path}/v1";
      models = home_models [
        local_llm.router.auto_model
        local_llm.router.colab_model
      ];
      defaultModel = local_llm.router.auto_model;
    };
  };
  base_settings = {
    # 返信の書き直しが GPU の順番を待つ時間に合わせる。待つ間は hermes-claudish が動いていることを知らせるので、
    # 固まったモデルの呼び出しを 10 分で止める agent.turn_liveness は、既定のままにする。
    agent.gateway_timeout = rewriter.caller_timeout_seconds;
    # プラグインには、上限の 600 秒を超える制限時間を設定できない。0 で打ち切らない。固まったプラグインは gateway_timeout が止める。
    plugins.hook_callback_timeout = 0;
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
  };
  shared_skills =
    config:
    let
      root = config.local.owner.agent_config_root or null;
      uses_agent_config = lib.any (package: (package.name or "") == "agent-sync") config.home.packages;
    in
    lib.optional (
      root != null && uses_agent_config
    ) "${config.home.homeDirectory}/${root}/hermes-skills";
in
{
  inherit shared_skills;
  webapp_port = 9120;
  google_api_key = "hermes-agent/google-api-key";
  backup_dir = "hermes-backup";
  install_skill =
    config: name: source:
    ''
      skills_dir=${lib.escapeShellArg "${config.home.homeDirectory}/.hermes/skills"}
      if [ -L "$skills_dir" ]; then
        warnEcho "$skills_dir がリンクなので、${name} スキルを置かない。実体のディレクトリにしてから switch し直す"
      else
        run install -Dm0644 ${source} "$skills_dir/${name}/SKILL.md"
      fi
    ''
    + lib.concatMapStrings (dir: ''
      old_skill=${lib.escapeShellArg "${dir}/${name}/SKILL.md"}
      case "$(readlink "$old_skill")" in
        /nix/store/*) run rm "$old_skill" ;;
      esac
    '') (shared_skills config);
  inherit base_settings provider_entry;
  settings = base_settings // {
    providers = home_providers;
  };
  resident_settings = {
    agent.disabled_toolsets = [
      "tts"
      "image_gen"
      "video_gen"
    ];
    stt.enabled = false;
    # Claude は Claude Code（プロバイダー claude-cli）だけで動かす。これが無いと、同梱の anthropic が Claude Code のログインを
    # 借りて API を直接呼び、サブスクリプションの枠ではなく追加の料金になる。
    auth.adopt_external_logins = false;
  };
}
