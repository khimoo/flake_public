# 手段: T3 Code（Claude Code や Codex などのエージェントを1つの画面で動かす）と、その上で動く pstack-t3 を使う。
# Hermes や agy は重いコーディング作業を t3-pstack スキル（agents-private）の手順に従い、t3-pstack-run でここへ渡す。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  agent_links = import ./agent_links.nix {
    inherit lib;
    root = config.local.owner.agent_config_root;
    home = config.home.homeDirectory;
  };
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  polystrataApi = "http://${tailnet_web.names.local_llm}/v1";
  routerApi = "http://${tailnet_web.names.local_llm}${local_llm.router.path}/v1";
  polystrataModel = local_llm.model;
  polystrataName = "Qwen4 35B-A3B GSQ-RCO IQ3_XXS (local)";
  routerModels = {
    ${local_llm.router.auto_model} = "Muse Glimmer 1.5 (Colab) -> Qwen4 35B (local fallback)";
    ${local_llm.router.colab_model} = "Muse Glimmer 1.5 (Colab only)";
  };
  contextWindow = local_llm.context_length;
  maxOutputTokens = 16384;
  openAiCompatSettings = baseURL: {
    inherit baseURL;
    timeout = false;
    headerTimeout = false;
    chunkTimeout = false;
  };
  localModelSpec = name: {
    inherit name;
    capabilities = {
      tools = true;
      input = [ "text" ];
      output = [ "text" ];
      reasoning = {
        supported = true;
        effort = [
          "low"
          "medium"
          "high"
          "xhigh"
        ];
      };
    };
    limit = {
      context = contextWindow;
      output = maxOutputTokens;
    };
  };
  opencodeConfig = {
    "$schema" = "https://opencode.ai/config.json";
    providers = {
      polystrata = {
        name = "PolyStrata (local)";
        package = "@ai-sdk/openai-compatible";
        settings = openAiCompatSettings polystrataApi;
        models.${polystrataModel} = localModelSpec polystrataName;
      };
      local-router = {
        name = "Colab Glimmer -> Local Qwen4 Router";
        package = "@ai-sdk/openai-compatible";
        settings = openAiCompatSettings routerApi;
        models = lib.mapAttrs (_: localModelSpec) routerModels;
      };
    };
    agents.title.model = "polystrata/${polystrataModel}#low";
  };
  piProvider = baseUrl: models: {
    inherit baseUrl;
    api = "openai-completions";
    # 認証の無いサーバーでも、apiKey が無いモデルは Pi の一覧に出ない。
    apiKey = "local";
    compat.maxTokensField = "max_tokens";
    models = lib.mapAttrsToList (id: name: {
      inherit id name contextWindow;
      maxTokens = maxOutputTokens;
      reasoning = true;
      thinkingLevelMap = {
        minimal = null;
        xhigh = "xhigh";
      };
      input = [ "text" ];
    }) models;
  };
  piModels.providers = {
    local-router = piProvider routerApi routerModels;
    polystrata = piProvider polystrataApi { ${polystrataModel} = polystrataName; };
  };
  t3_pstack_run = pkgs.writeShellApplication {
    name = "t3-pstack-run";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.git
      pkgs.jq
      pkgs.systemd
      pkgs.t3code
    ];
    text = builtins.readFile ./t3-pstack-run.sh;
  };
in
{
  imports = [ ./pstack-t3-catalog.nix ];
  home.packages = [
    pkgs.pi
    t3_pstack_run
  ];
  # pstack-t3 は flake の入力で revision を固定する。スキルのリンクは pstack-t3-catalog.nix が張る。
  home.file.".local/share/pstack-t3".source = pkgs.pstack-t3;
  # $setup-pstack が書く役割ごとのモデルの表（roles.json）を、設定 repo に置いて全ホストで共有する。
  # pstack-t3 は一時ファイルからの rename で書き込み、ファイルへのリンクを実ファイルに置き換えるので、ディレクトリをリンクする。
  xdg.configFile.pstack-t3.source = config.lib.file.mkOutOfStoreSymlink (
    agent_links.root + "/pstack-t3"
  );
  # OpenCode が読む、service_host(local_llm) のモデルの定義（PolyStrata 直接 / Colab 優先フォールバックルーター）。
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON opencodeConfig;
  # Pi はモデル定義と拡張を ~/.pi/agent から読む。認証や設定は Pi 自身が同じディレクトリに書くので、ファイル単位で置く。
  home.file.".pi/agent/models.json".text = builtins.toJSON piModels;
  home.file.".pi/agent/extensions/local-loop-guard.ts".source = ./pi/local-loop-guard.ts;
  systemd.user.services.t3code = {
    Unit = {
      Description = "T3 Code のサーバー（エージェントのスレッドを動かし、http://127.0.0.1:3773 に画面を出す）";
    };
    Service = {
      ExecStart = "${lib.getExe' pkgs.t3code "t3"} serve --host 127.0.0.1 --port 3773 --no-browser";
      # ログインセッションの無いホスト（WSL、GCE）でも、T3 が claude や codex を PATH から起動できるようにする。
      Environment = [
        "PATH=%h/.local/share/agent-launchers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin:/run/wrappers/bin"
      ];
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
