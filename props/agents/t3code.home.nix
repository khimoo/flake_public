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
  polystrataPort = 8080;
  routerPort = 8082;
  polystrataModel = "qwen4-35b-a3b-gsq-rco-iq3_xxs";
  routerModel = "glimmer-or-qwen4";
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
      context = 131072;
      output = 32768;
    };
  };
  opencodeConfig = {
    "$schema" = "https://opencode.ai/config.json";
    providers = {
      polystrata = {
        name = "PolyStrata (local)";
        package = "@ai-sdk/openai-compatible";
        settings = openAiCompatSettings polystrataPort;
        models.${polystrataModel} = localModelSpec "Qwen4 35B-A3B GSQ-RCO IQ3_XXS (local)";
      };
      local-router = {
        name = "Colab Glimmer -> Local Qwen4 Router";
        package = "@ai-sdk/openai-compatible";
        settings = openAiCompatSettings routerPort;
        models.${routerModel} = localModelSpec "Muse Glimmer 1.5 (Colab) -> Qwen4 35B (local fallback)";
      };
    };
    agents.title.model = "polystrata/${polystrataModel}#low";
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
  home.packages = [ colabGlimmer ];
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
