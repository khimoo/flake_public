# 手段: Muse Glimmer 1.5 を llama.cpp で動かし、OpenAI 互換の API を http://127.0.0.1:8080/v1 に出す（docs/howtouse/local-llm.md）。
{ host, pkgs, ... }:
let
  gguf =
    file: hash:
    pkgs.fetchurl {
      url = "https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF/resolve/916bf4e6737f6e99751310a7d4c569f21da516aa/${file}";
      inherit hash;
    };
  cache = "/var/cache/llama-cpp";
  presets = (pkgs.formats.ini { }).generate "llama-models.ini" {
    "muse-glimmer-1.5" = {
      model = gguf "Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf" "sha256-3tILO7Ppi5hypT5uTFm0suTHfXk8lVmsXFNNQVrd65E=";
      mmproj = gguf "mmproj-Muse-Glimmer-1.5-30B-INT4.gguf" "sha256-e3zK8NBXMtQsbEGt0WYWCGz/30JsfFW5Rg24JCnaKCc=";
      mmproj-offload = false;
      ctx-size = 131072;
      parallel = 1;
      flash-attn = "on";
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";

      n-gpu-layers = host.local_llm_gpu_layers;
      batch-size = 1024;
      ubatch-size = 1024;

      # 既定の GPU 共有メモリに重みを置くと NUMAPolicy が効かない。
      # repack を有効に戻すと、CPU 側の層のプロンプト処理を GPU に任せられなくなる。
      no-host = true;
      repack = false;
      load-mode = "none";

      model-draft = gguf "dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf" "sha256-9gq23uEIfYMM6hYei5qgGQ/k4d2FenjKqJKqJmT0YdI=";
      spec-type = "draft-dflash2";
      spec-draft-n-max = 4;
      spec-draft-n-ubatch = 64;
      gpu-layers-draft = "all";

      jinja = true;
      temp = 1.0;
      top-p = 0.95;
      top-k = 64;

      # GPU はゲームや gpu-queue のジョブと共用なので、使わない間はモデルを降ろす。
      sleep-idle-seconds = 120;
      cache-ram = 2048;
      cache-disk = cache;
      cache-disk-max-size = 4096;
    };
  };
in
{
  services.llama-cpp = {
    package = pkgs.callPackage ./llama-cpp-glimmer { };
    settings = {
      models-preset = presets;
      models-max = 1;
      # ブラウザで開いたページから、この API を呼ばせない。
      cors-origins = "localhost";
    };
  };

  systemd.services.llama-cpp = {
    # DynamicUser にはホームがないので、Mesa のシェーダーキャッシュの置き場を渡す。
    environment.MESA_SHADER_CACHE_DIR = "${cache}/mesa";
    serviceConfig = {
      # 一つの NUMA ノードに重みを寄せると、そのノードのメモリがあふれる。
      NUMAPolicy = "interleave";
      NUMAMask = "all";
    };
  };
}
