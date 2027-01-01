# PolyStrata v0.2.20-poly.18 (Linux x64) + Python API server + model fetcher.
# モデル本体（Qwen4 が 37 GB、Gemma 4 が 15 GB）は /nix/store に複製せず、起動前スクリプト（polystrata-fetch-models）が
# 固定の URL と SHA-256 で /var/lib/polystrata/models に配置・検証する。
{
  lib,
  stdenv,
  fetchurl,
  fetchFromGitHub,
  applyPatches,
  python3,
  curl,
  coreutils,
  bash,
  writeShellApplication,
  cudaPackages_13_0,
  # engines の行の名前。
  engine,
  qwenModel,
  # null なら、Gemma 4 のファイルも設定も置かない。
  gemmaModel ? null,
  contextLength,
  reserveVramMib,
  # null なら、空き VRAM を確かめずに読み込む。
  loadVramMib ? null,
  # 会話の KV キャッシュを、ドライバが固定した RAM に置く（--kv-block-cache）。
  kvBlockCache,
}:
let
  version = "0.2.20-poly.18";
  rev = "1d358f5cc985e559ff9ec0517c23836cb659e4a5";

  polystrataSrc = applyPatches {
    name = "polystrata-source";
    src = fetchFromGitHub {
      owner = "simplexai-labs";
      repo = "PolyStrata";
      inherit rev;
      hash = "sha256-XP0pfWnWcC6qRoeYVaw/AsQVrHcY+Vq7tV/mwJfxIWs=";
    };
    patches = [
      # 上流は、モデルを切り替えるとき、空き VRAM（min_free_vram_mib）を確かめずにエンジンを起動する。起動を要求の処理に
      # 任せると、確かめてから読み込む。
      ./switch-starts-lazily.patch
      # 上流は、要求を実行中に数える前に本文を求める。中継（gate.py）が途中で消えると、次のタスクが始まった後に計算を始める。
      ./reserve-before-body.patch
    ];
  };

  engines = {
    rdna2 = {
      asset = "strata-poly-linux-x64-hip-rdna2-7519242a8142cce4.tar.gz";
      hash = "sha256-arvuAOknLfxQ9+GaPNE51CS0DnrUjI67gg24Ks6vgsg=";
      backend = "hip";
      libraryPath = "${stdenv.cc.cc.lib}/lib:@out@/libexec/engine/rocm/lib";
    };
    # libcuda.so.1 はドライバのもので、動かすサービスが LD_LIBRARY_PATH で渡す。
    cuda13 = {
      asset = "strata-poly-linux-x64-cuda13-932700327a247a50.tar.gz";
      hash = "sha256-3zsqZFr1DACgvfiOBOlHx+MVT8BfAXEIpXvc/boWc3w=";
      # 上流のサーバは、backend の無い設定を CUDA として扱う。
      backend = null;
      libraryPath = lib.makeLibraryPath [
        stdenv.cc.cc
        cudaPackages_13_0.libcublas
        cudaPackages_13_0.cuda_cudart
      ];
    };
  };
  selected = engines.${engine};

  engineTarball = fetchurl {
    url = "https://github.com/simplexai-labs/PolyStrata/releases/download/v${version}/${selected.asset}";
    inherit (selected) hash;
  };

  # 生成する JSON の、値があるときだけ書く行。
  field =
    name: value: lib.optionalString (value != null) "  \"${name}\": ${builtins.toJSON value},\n";

  pyEnv = python3.withPackages (
    ps: with ps; [
      jinja2
      pyyaml
      regex
      psutil
      requests
      numpy
      pillow
    ]
  );

  # ISTA-DASLab Qwen4-35B-A3B GSQ-RCO IQ3_XXS (BF16 比 100.2%, RAM 下限 24 GB)
  modelRev = "0742705378427bf2655f4cfbbfa4cc1a03d37a97";
  modelBase = "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/${modelRev}";
  shard1Name = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf";
  shard2Name = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf";
  shard1Url = "${modelBase}/${shard1Name}";
  shard2Url = "${modelBase}/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf";
  shard1Sha256 = "6c9edd5ee7913f23bb57160408b0f9c7acf9d92354b84dcaba7bdbc0a0e5b033";
  shard2Sha256 = "537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e";
  shard1Size = "15537914144";
  shard2Size = "21760487616";

  # Google の QAT（4 ビットで動かす前提の学習）の重みを Unsloth が量子化したもの。返信を日本語に書き直すのに使う。
  gemmaBase = "https://huggingface.co/unsloth/gemma-4-26B-A4B-it-qat-GGUF/resolve/7b92b5b28818151e8669af2e45e88d6086f490dd";
  gemmaName = "gemma-4-26B-A4B-it-qat-UD-Q4_K_XL.gguf";
  gemmaSha256 = "a7c5bc715f5ff8e99a3e8901ce7d2b42b402c669bf24f7c5250747633d0f5891";
  gemmaSize = "14249047104";
  gemmaDraftName = "mtp-gemma-4-26B-A4B-it-Q8_0.gguf";
  gemmaDraftSha256 = "75f58e20c32281d1adc086c0569d53f147e8d81a7b8493cf4a73a028415f67af";
  gemmaDraftSize = "461785600";
  gemma = lib.mapAttrs (_: lib.optionalString (gemmaModel != null)) {
    packDir = "/gemma4";
    fetch = ''
      fetch_and_verify "${gemmaBase}/${gemmaName}" "$MODELS/${gemmaName}" "${gemmaSize}" "${gemmaSha256}"
      fetch_and_verify "${gemmaBase}/MTP/${gemmaDraftName}" "$MODELS/${gemmaDraftName}" "${gemmaDraftSize}" "${gemmaDraftSha256}"
    '';
    tokenizer = ''

      if [ ! -f "$PACK/gemma4/tokenizer/vocab.json" ]; then
        echo "polystrata: extracting Gemma 4 tokenizer into $PACK/gemma4/tokenizer ..."
        ${pyEnv}/bin/python "@out@/share/polystrata/terminal/tools/strata_tokenizer.py" \
          --gguf "$MODELS/${gemmaName}" \
          --out "$PACK/gemma4"
      fi
    '';
    config = ''

      # 同じフォルダの strata-*.json は、要求の model で名指しされたときに切り替わる。
      cat > "$STATE_DIR/strata-gemma4.json" <<JSON
      {
        "exe": "@out@/libexec/strata-poly-wrapped",
        "args": [
          "--model", "$STATE_DIR/models/${gemmaName}",
          "--max-context", "32768",
          "--expert-profile", "$STATE_DIR/pack/gemma4/expert-profile.txt",
          "--draft-model", "$STATE_DIR/models/${gemmaDraftName}",
          "--kv-whole",
          "--vram-reserve-mib", "${toString reserveVramMib}",
          "--any-node"
        ],
        "cwd": "@out@/share/polystrata/terminal",
        "tokenizer": "$STATE_DIR/pack/gemma4/tokenizer",
        "model_name": "${gemmaModel}",
        "display_name": "Gemma 4 26B-A4B QAT-UD-Q4_K_XL",
      ${field "backend" selected.backend}  "lazy_load": true,
      ${field "min_free_vram_mib" loadVramMib}  "log": "$STATE_DIR/strata-gemma4.log"
      }
      JSON
    '';
  };
in
stdenv.mkDerivation {
  pname = "polystrata-qwen4-${engine}";
  inherit version;
  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/libexec/engine" "$out/share/polystrata"
    tar -xzf ${engineTarball} -C "$out/libexec/engine"
    cp -r ${polystrataSrc}/terminal "$out/share/polystrata/terminal"

    cat > "$out/libexec/strata-poly-wrapped" <<'EOF'
#!${bash}/bin/bash
set -euo pipefail
export LD_LIBRARY_PATH="${selected.libraryPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec ${stdenv.cc.bintools.dynamicLinker} "@out@/libexec/engine/strata-poly" "$@"
EOF
    substituteInPlace "$out/libexec/strata-poly-wrapped" --replace-fail "@out@" "$out"
    chmod +x "$out/libexec/strata-poly-wrapped"

    cat > "$out/bin/polystrata-fetch-models" <<'EOF'
#!${bash}/bin/bash
set -euo pipefail
STATE_DIR="''${1:-/var/lib/polystrata}"
MODELS="$STATE_DIR/models"
PACK="$STATE_DIR/pack"
mkdir -p "$MODELS" "$PACK${gemma.packDir}"

fetch_and_verify() {
  local url="$1" dst="$2" expected_size="$3" expected_sha="$4"
  local actual_size=0
  if [ -f "$dst" ]; then
    actual_size=$(${coreutils}/bin/stat -c '%s' "$dst")
  fi
  if [ "$actual_size" != "$expected_size" ]; then
    echo "polystrata: fetching $(basename "$dst") ..."
    ${curl}/bin/curl -fSL -C - -o "$dst" "$url"
    echo "$expected_sha  $dst" | ${coreutils}/bin/sha256sum -c -
  fi
}

fetch_and_verify "${shard1Url}" "$MODELS/${shard1Name}" "${shard1Size}" "${shard1Sha256}"
fetch_and_verify "${shard2Url}" "$MODELS/${shard2Name}" "${shard2Size}" "${shard2Sha256}"
${gemma.fetch}
if [ ! -f "$PACK/qwen4exp-40x256.prof" ]; then
  ${coreutils}/bin/cp "@out@/libexec/engine/profiles/qwen4exp-40x256.prof" "$PACK/qwen4exp-40x256.prof"
  ${coreutils}/bin/chmod 0644 "$PACK/qwen4exp-40x256.prof"
fi

if [ ! -f "$PACK/tokenizer/vocab.json" ]; then
  echo "polystrata: extracting Qwen4 tokenizer into $PACK/tokenizer ..."
  ${pyEnv}/bin/python "@out@/share/polystrata/terminal/tools/strata_tokenizer.py" \
    --gguf "$MODELS/${shard1Name}" \
    --out "$PACK"
fi
${gemma.tokenizer}EOF
    substituteInPlace "$out/bin/polystrata-fetch-models" --replace-fail "@out@" "$out"
    chmod +x "$out/bin/polystrata-fetch-models"

    cat > "$out/bin/polystrata-server" <<'EOF'
#!${bash}/bin/bash
set -euo pipefail
STATE_DIR="''${1:-/var/lib/polystrata}"
PORT="''${2:?port}"
CFG="$STATE_DIR/strata-qwen4-gsq.json"

cat > "$CFG" <<JSON
{
  "exe": "@out@/libexec/strata-poly-wrapped",
  "args": [
    "--model", "$STATE_DIR/models/${shard1Name}",
    "--max-context", "${toString contextLength}",
    "--expert-profile", "$STATE_DIR/pack/qwen4exp-40x256.prof",
    "--kv", "q8_0",
${lib.optionalString kvBlockCache "    \"--kv-block-cache\",\n"}    "--prompt-batch", "512",
    "--stage-mib", "128",
    "--vram-reserve-mib", "${toString reserveVramMib}",
    "--any-node",
    "--draft-vocab-file", "@out@/share/polystrata/terminal/data/draft_vocab.bin",
    "--draft-head-q4"
  ],
  "cwd": "@out@/share/polystrata/terminal",
  "tokenizer": "$STATE_DIR/pack/tokenizer",
  "model_name": "${qwenModel}",
  "display_name": "Qwen4-35B-A3B GSQ-RCO IQ3_XXS",
  "arch": "qwen4exp",
${field "backend" selected.backend}  "host": "127.0.0.1",
  "port": $PORT,
  "lazy_load": true,
  "conversation_cache_mib": 4096,
  "conversation_cache_disk_dir": "$STATE_DIR/conversations",
  "conversation_cache_disk_mib": 8192,
${field "min_free_vram_mib" loadVramMib}  "switch_on_request": true,
  "log": "$STATE_DIR/strata-qwen4-gsq.log"
}
JSON
${gemma.config}
exec ${pyEnv}/bin/python "@out@/share/polystrata/terminal/serve/server.py" \
  --engine strata \
  --config "$CFG" \
  --port "$PORT"
EOF
    substituteInPlace "$out/bin/polystrata-server" --replace-fail "@out@" "$out"
    chmod +x "$out/bin/polystrata-server"
    runHook postInstall
  '';

  passthru = {
    inherit pyEnv;
    terminal = "${polystrataSrc}/terminal";
  };

  meta = {
    description = "PolyStrata inference server for Qwen4-35B-A3B GSQ-RCO and Gemma 4 26B-A4B";
    platforms = [ "x86_64-linux" ];
  };
}
