# 手段: T3 Code（Claude Code や Codex などのエージェントを1つの画面で動かす）と、その上で動く pstack-t3 を使う。
# Hermes や agy は重いコーディング作業を t3-pstack スキル（agents-private）の手順に従い、t3-pstack-run でここへ渡す。
# ローカルのモデルは local.llm.providers（llm_providers.home.nix）で受け取る。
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
  inherit (config.local.llm) providers titleModel;
  opencodeConfig = {
    "$schema" = "https://opencode.ai/config.json";
    providers = lib.mapAttrs (_: provider: {
      inherit (provider) name;
      package = "@ai-sdk/openai-compatible";
      settings = {
        baseURL = provider.baseUrl;
        timeout = false;
        headerTimeout = false;
        chunkTimeout = false;
      };
      models = lib.mapAttrs (_: model: {
        inherit (model) name;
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
          context = model.contextWindow;
          output = model.maxOutputTokens;
        };
      }) provider.models;
    }) providers;
  }
  // lib.optionalAttrs (titleModel != null) { agents.title.model = titleModel; };
  piModels.providers = lib.mapAttrs (_: provider: {
    inherit (provider) baseUrl;
    api = "openai-completions";
    # 認証の無いサーバーでも、apiKey が無いモデルは Pi の一覧に出ない。
    apiKey = "local";
    compat.maxTokensField = "max_tokens";
    models = lib.mapAttrsToList (id: model: {
      inherit id;
      inherit (model) name contextWindow;
      maxTokens = model.maxOutputTokens;
      reasoning = true;
      thinkingLevelMap = {
        minimal = null;
        xhigh = "xhigh";
      };
      input = [ "text" ];
    }) provider.models;
  }) providers;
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
  imports = [
    ./pstack-t3-catalog.nix
    ./llm_providers.home.nix
  ];
  home.packages = [
    pkgs.pi
    t3_pstack_run
  ];
  # pstack-t3 は flake の入力で revision を固定する。スキルのリンクは pstack-t3-catalog.nix が張る。
  home.file.".local/share/pstack-t3".source = pkgs.pstack-t3;
  # $setup-pstack が役割ごとのモデルの表（roles.json）を書くディレクトリ。
  # pstack-t3 は一時ファイルからの rename で書き込み、ファイルへのリンクを実ファイルに置き換えるので、ディレクトリをリンクする。
  xdg.configFile.pstack-t3 = lib.mkIf config.local.t3code.shareRolesWithRepo {
    source = config.lib.file.mkOutOfStoreSymlink (agent_links.root + "/pstack-t3");
  };
  xdg.configFile."opencode/opencode.json" = lib.mkIf (providers != { }) {
    text = builtins.toJSON opencodeConfig;
  };
  # Pi はモデル定義と拡張を ~/.pi/agent から読む。認証や設定は Pi 自身が同じディレクトリに書くので、ファイル単位で置く。
  home.file.".pi/agent/models.json" = lib.mkIf (providers != { }) {
    text = builtins.toJSON piModels;
  };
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
