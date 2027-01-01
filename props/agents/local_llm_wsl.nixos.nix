# 手段: PolyStrata（Qwen4-35B-A3B GSQ-RCO IQ3_XXS）を、WSL の中から Windows の NVIDIA ドライバで動かす
# （docs/howtouse/wsl.md、docs/architecture/wsl.md）。GPU Queue を使わないので、サーバが窓口のポートで直接待つ。
{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
in
{
  imports = [ ./polystrata.nixos.nix ];

  local.polystrata = {
    inherit (local_llm) port;
    package = pkgs.callPackage ./polystrata {
      engine = "cuda13";
      qwenModel = local_llm.model;
      contextLength = local_llm.context_length;
      # 上流が Windows の 5.5〜9.5 GiB の GPU で空けておく量（v0.2.20-poly.18 の setup.py の
      # qwen4_wddm_reserve_floor_mib）。足りないと Windows が VRAM の中身を RAM に移す。WSL も同じドライバを通るが、
      # 上流のサーバは WSL を Linux として扱い、この量を足さない。
      reserveVramMib = 640;
      # WSL のドライバが cudaHostAlloc で固定できる RAM は、合わせて約 1 GiB しかない（同じ版の engine/src/core/layer.cpp）。
      # この機能は 65,536 トークンで約 680 MiB を固定し、断られるとエンジンが起動しない。
      kvBlockCache = false;
    };
  };

  systemd.services.polystrata = {
    description = "PolyStrata local LLM server (Qwen4-35B-A3B)";
    # Windows のドライバの libcuda.so.1（エンジン）と libnvidia-ml.so.1（VRAM を読むサーバ）。
    environment.LD_LIBRARY_PATH = "/usr/lib/wsl/lib";
  };
}
