# 手段: T3 Code（Claude Code や Codex などのエージェントを1つの画面で動かす）と、その上で動く pstack-t3 を使う。
# Hermes や agy は重いコーディング作業を t3-pstack スキル（agents-private）経由でここへ渡す。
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
  llm_router = import ./llm_router.nix { };
  polystrataPort = 8080;
  routerPort = llm_router.port;
  polystrataModel = "qwen4-35b-a3b-gsq-rco-iq3_xxs";
  routerModel = llm_router.model;
  polystrataName = "Qwen4 35B-A3B GSQ-RCO IQ3_XXS (local)";
  routerName = "Muse Glimmer 1.5 (Colab) -> Qwen4 35B (local fallback)";
  # Colab の L4 で動く Glimmer の --ctx-size。これより大きく知らせると、クライアントが圧縮せずに送り、HTTP 400 を繰り返す。
  contextWindow = 65536;
  maxOutputTokens = 16384;
  openAiCompatSettings = port: {
    baseURL = "http://127.0.0.1:${toString port}/v1";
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
        settings = openAiCompatSettings polystrataPort;
        models.${polystrataModel} = localModelSpec polystrataName;
      };
      local-router = {
        name = "Colab Glimmer -> Local Qwen4 Router";
        package = "@ai-sdk/openai-compatible";
        settings = openAiCompatSettings routerPort;
        models.${routerModel} = localModelSpec routerName;
      };
    };
    agents.title.model = "polystrata/${polystrataModel}#low";
  };
  piProvider = port: id: name: {
    baseUrl = "http://127.0.0.1:${toString port}/v1";
    api = "openai-completions";
    # 認証の無いサーバーでも、apiKey が無いモデルは Pi の一覧に出ない。
    apiKey = "local";
    compat.maxTokensField = "max_tokens";
    models = [
      {
        inherit id name contextWindow;
        maxTokens = maxOutputTokens;
        reasoning = true;
        thinkingLevelMap = {
          minimal = null;
          xhigh = "xhigh";
        };
        input = [ "text" ];
      }
    ];
  };
  piModels.providers = {
    local-router = piProvider routerPort routerModel routerName;
    polystrata = piProvider polystrataPort polystrataModel polystrataName;
  };
  colabGlimmer = pkgs.writeShellApplication {
    name = "colab-glimmer";
    runtimeInputs = [
      pkgs.python3
      pkgs.curl
      pkgs.coreutils
    ];
    runtimeEnv = {
      COLAB_GLIMMER_NOTEBOOK = "${./llm-fallback-router/glimmer-1.5-colab.ipynb}";
    };
    text = builtins.readFile ./llm-fallback-router/colab-glimmer.sh;
  };
in
{
  imports = [ ./pstack-t3-catalog.nix ];
  home.packages = [
    colabGlimmer
    pkgs.pi
  ];
  # pstack-t3 は flake の入力で revision を固定する。スキルのリンクは pstack-t3-catalog.nix が張る。
  home.file.".local/share/pstack-t3".source = pkgs.pstack-t3;
  # $setup-pstack が書く役割ごとのモデルの表（roles.json）を、設定 repo に置いて全ホストで共有する。
  # pstack-t3 は一時ファイルからの rename で書き込み、ファイルへのリンクを実ファイルに置き換えるので、ディレクトリをリンクする。
  xdg.configFile.pstack-t3.source = config.lib.file.mkOutOfStoreSymlink (
    agent_links.root + "/pstack-t3"
  );
  # OpenCode が読むローカルプロバイダ定義（PolyStrata 直接 / Colab 優先フォールバックルーター）。
  # ポートやモデル ID を llm-fallback-router と 1 箇所で揃えて宣言的に管理する。
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON opencodeConfig;
  # Pi はモデル定義と拡張を ~/.pi/agent から読む。認証や設定は Pi 自身が同じディレクトリに書くので、ファイル単位で置く。
  home.file.".pi/agent/models.json".text = builtins.toJSON piModels;
  home.file.".pi/agent/extensions/local-loop-guard.ts".source = ./pi/local-loop-guard.ts;
  systemd.user.services.llm-fallback-router = {
    Unit = {
      Description = "OpenAI 互換フォールバックルーター（Colab Glimmer 1.5 優先 -> ローカル PolyStrata Qwen4）";
    };
    Service = {
      ExecStart = "${lib.getExe pkgs.python3} ${./llm-fallback-router/router.py}";
      Environment = [
        "LLM_ROUTER_PORT=${toString routerPort}"
        "LOCAL_QWEN4_BASE=http://127.0.0.1:${toString polystrataPort}"
        "LOCAL_QWEN4_MODEL=${polystrataModel}"
        "LLM_ROUTER_MODEL_ID=${routerModel}"
        "LLM_ROUTER_CONTEXT_LENGTH=${toString contextWindow}"
      ];
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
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
