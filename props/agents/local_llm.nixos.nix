# 手段: PolyStrata（Qwen4-35B-A3B GSQ-RCO IQ3_XXS と Gemma 4 26B-A4B QAT）を AMD RDNA2 HIP で動かす
# （docs/howtouse/local-llm.md）。使う側は、GPU の順番を取る窓口（local_llm.home.nix）を通す。
{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  polystrata = pkgs.callPackage ./polystrata {
    qwenModel = local_llm.model;
    gemmaModel = local_llm.gemma_model;
    loadVramMib = local_llm.load_vram_mib;
    reserveVramMib = local_llm.reserve_vram_mib;
  };
  stateDir = "/var/lib/polystrata";
in
{
  users.users.polystrata = {
    isSystemUser = true;
    group = "polystrata";
    extraGroups = [
      "render"
      "video"
    ];
    home = stateDir;
  };
  users.groups.polystrata = { };

  environment.systemPackages = [ polystrata ];

  systemd.services.polystrata = {
    description = "PolyStrata local LLM server (Qwen4-35B-A3B and Gemma 4 26B-A4B)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # 長いプロンプトの読み込み中に、GPU のコピーエンジン（SDMA）が割り当ての外れた RAM を読んでエンジンが落ちる
    # （docs/howtouse/local-llm.md）。コピーを SDMA に任せない。読み込みは 1〜2 割遅くなる。
    environment.HSA_ENABLE_SDMA = "0";
    serviceConfig = {
      User = "polystrata";
      Group = "polystrata";
      StateDirectory = "polystrata";
      StateDirectoryMode = "0750";
      ExecStartPre = "${polystrata}/bin/polystrata-fetch-models ${stateDir}";
      ExecStart = "${polystrata}/bin/polystrata-server ${stateDir} ${toString local_llm.engine_port}";
      Restart = "on-failure";
      RestartSec = 5;
      # 一つの NUMA ノードに重みを寄せるとメモリが偏るため全ノードに分散する。
      NUMAPolicy = "interleave";
      NUMAMask = "all";
    };
  };
}
