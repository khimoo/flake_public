# 手段: Hermes について、常駐させる側、見張る側（hermes_watch）、スキルを置く側が同じ値を読む決まりごと。
{ lib }:
let
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
  rewriter = import ./rewriter.nix;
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
  # 設定 repo にあるスキルの置き場。設定 repo を持たないユーザーでは空になる。
  shared_skills =
    config:
    let
      root = config.local.owner.agent_config_root or null;
    in
    lib.optional (root != null) "${config.home.homeDirectory}/${root}/hermes-skills";
in
{
  inherit shared_skills;
  webapp_port = 9120;
  # ユーザーの XDG の設定・状態ディレクトリからの相対パス。
  google_api_key = "hermes-agent/google-api-key";
  backup_dir = "hermes-backup";
  # このリポジトリのスキルを ~/.hermes/skills に置く activation。そこは Hermes も書き込む実体のディレクトリなので、
  # リンクになっていれば、リンク先（設定 repo など）に書かずに警告する。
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
    # ~/.hermes/skills が設定 repo へのリンクだった世代は、その中に store へのリンクを置いた。残っていると aiboard の
    # 住人に同じ名前のスキルが 2 つ見え、Hermes 1.0.6 はどちらも読み込まない（agent/skill_utils.py の pick_skill_candidate）。
    + lib.concatMapStrings (dir: ''
      old_skill=${lib.escapeShellArg "${dir}/${name}/SKILL.md"}
      case "$(readlink "$old_skill")" in
        /nix/store/*) run rm "$old_skill" ;;
      esac
    '') (shared_skills config);
  settings = {
    # 返信の書き直し（hermes-claudish）は GPU の順番を待ち、その間は会話に動きがない。Hermes の既定の 30 分では、書き直しの前に会話が止まる。
    agent.gateway_timeout = rewriter.caller_timeout;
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
    # nixos-desktop のモデル（use_local_llm が llm.home.arpa を引けるようにする）。どれを使うかは利用者が選ぶ。
    # colab-glimmer は、止まっている Colab を起動して CU を使う。
    providers = {
      local-qwen4 = llm_provider "Qwen4 35B (local)" "" [ local_llm.model ];
      local-router = llm_provider "Glimmer (Colab) / Qwen4" local_llm.router.path [
        local_llm.router.auto_model
        local_llm.router.colab_model
      ];
    };
  };
}
