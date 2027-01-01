# 手段: PolyStrata（Qwen4-35B-A3B GSQ-RCO IQ3_XXS と Gemma 4 26B-A4B QAT）を AMD RDNA2 HIP で動かす
# （docs/howtouse/local-llm.md）。使う側は、GPU の順番を取る窓口（local_llm.home.nix）を通す。
{ config, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
in
{
  imports = [ ./polystrata.nixos.nix ];

  local.polystrata = {
    port = local_llm.engine_port;
    package = pkgs.callPackage ./polystrata {
      engine = "rdna2";
      qwenModel = local_llm.model;
      gemmaModel = local_llm.gemma_model;
      contextLength = 131072;
      loadVramMib = local_llm.load_vram_mib;
      reserveVramMib = local_llm.reserve_vram_mib;
      kvBlockCache = true;
    };
  };

  users.users.polystrata.extraGroups = [
    "render"
    "video"
  ];

  environment.systemPackages = [ config.local.polystrata.package ];

  systemd.services.polystrata = {
    description = "PolyStrata local LLM server (Qwen4-35B-A3B and Gemma 4 26B-A4B)";
    # 長いプロンプトの読み込み中に、GPU のコピーエンジン（SDMA）が割り当ての外れた RAM を読んでエンジンが落ちる
    # （docs/howtouse/local-llm.md）。コピーを SDMA に任せない。読み込みは 1〜2 割遅くなる。
    environment.HSA_ENABLE_SDMA = "0";
    serviceConfig = {
      # 一つの NUMA ノードに重みを寄せるとメモリが偏るため全ノードに分散する。
      NUMAPolicy = "interleave";
      NUMAMask = "all";
    };
  };
}
