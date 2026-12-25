# 手段: Colab の Glimmer とローカルの Qwen4 を、モデル名で選べる 1 つの窓口（llm-fallback-router）と、Colab 側を操作する CLI。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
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
  home.packages = [ colabGlimmer ];
  systemd.user.services.llm-fallback-router = {
    Unit = {
      Description = "OpenAI 互換フォールバックルーター（Colab Glimmer 1.5 優先 -> ローカル PolyStrata Qwen4）";
    };
    Service = {
      ExecStart = "${lib.getExe pkgs.python3} ${./llm-fallback-router/router.py}";
      Environment = [
        "LLM_ROUTER_PORT=${toString local_llm.router.port}"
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
}
