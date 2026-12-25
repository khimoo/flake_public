# 手段: Colab の Glimmer とローカルの Qwen4 を、モデル名で選べる 1 つの窓口（llm-fallback-router）と、Colab を起動・停止するサービスと CLI。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  colabGlimmer = pkgs.writeShellApplication {
    name = "colab-glimmer";
    runtimeInputs = [
      (pkgs.callPackage ./llm-fallback-router/colab-cli.nix { })
      pkgs.coreutils
      pkgs.curl
      pkgs.gnused
      pkgs.jq
      pkgs.openssh
      pkgs.systemd
    ];
    runtimeEnv = {
      COLAB_GLIMMER_PORT = local_llm.router.colab_port;
      COLAB_GLIMMER_SCRIPT = "${./llm-fallback-router/glimmer-colab.py}";
    };
    text = builtins.readFile ./llm-fallback-router/colab-glimmer.sh;
  };
in
{
  home.packages = [ colabGlimmer ];
  systemd.user.services = {
    # CU を使うので自動では起動しない。`colab-glimmer start` か、colab-glimmer を名指しした要求が起動する。
    colab-glimmer = {
      Unit = {
        Description = "Google Colab で動く Muse Glimmer 1.5";
        # 起動し直すと、switch は Google の返事を待って失敗し、動いている GPU も手放す。
        X-SwitchMethod = "keep-old";
      };
      Service = {
        Type = "notify";
        NotifyAccess = "all";
        RuntimeDirectory = "colab-glimmer";
        RuntimeDirectoryMode = "0700";
        # PC が落ちたときなどに残った、前のセッション。
        ExecStartPre = "-${lib.getExe colabGlimmer} release";
        ExecStart = "${lib.getExe colabGlimmer} serve";
        ExecStopPost = "-${lib.getExe colabGlimmer} release";
        # Hermes が 1 回の応答を待つ時間（hermes.nix の stale_timeout_seconds）より短くする。
        TimeoutStartSec = 840;
      };
    };
    llm-fallback-router = {
      Unit = {
        Description = "OpenAI 互換フォールバックルーター（Colab Glimmer 1.5 優先 -> ローカル PolyStrata Qwen4）";
      };
      Service = {
        ExecStart = "${lib.getExe pkgs.python3} ${./llm-fallback-router/router.py}";
        Environment = [
          "PATH=${lib.makeBinPath [ pkgs.systemd ]}"
          "LLM_ROUTER_PORT=${toString local_llm.router.port}"
          "COLAB_GLIMMER_BASE=http://127.0.0.1:${toString local_llm.router.colab_port}"
          "LOCAL_QWEN4_BASE=http://127.0.0.1:${toString local_llm.port}"
          "LOCAL_QWEN4_MODEL=${local_llm.model}"
          "LLM_ROUTER_MODEL_ID=${local_llm.router.auto_model}"
          "LLM_ROUTER_CONTEXT_LENGTH=${toString local_llm.context_length}"
        ];
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install = {
        WantedBy = [ "default.target" ];
      };
    };
  };
}
