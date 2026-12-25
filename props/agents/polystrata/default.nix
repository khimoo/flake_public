# PolyStrata v0.2.20-poly.18 (Linux x64 HIP RDNA2) + Python API server + model fetcher.
# 37.3 GB のモデル本体は /nix/store に複製せず、起動前スクリプト（polystrata-fetch-models）が
# 固定の URL と SHA-256 で /var/lib/polystrata/models に配置・検証する。
{
  lib,
  stdenv,
  fetchurl,
  fetchFromGitHub,
  python3,
  curl,
  coreutils,
  bash,
  writeShellApplication,
  gpu-queue,
}:
let
  version = "0.2.20-poly.18";
  rev = "1d358f5cc985e559ff9ec0517c23836cb659e4a5";

  polystrataSrc = fetchFromGitHub {
    owner = "simplexai-labs";
    repo = "PolyStrata";
    inherit rev;
    hash = "sha256-XP0pfWnWcC6qRoeYVaw/AsQVrHcY+Vq7tV/mwJfxIWs=";
  };

  engineTarball = fetchurl {
    url = "https://github.com/simplexai-labs/PolyStrata/releases/download/v${version}/strata-poly-linux-x64-hip-rdna2-7519242a8142cce4.tar.gz";
    hash = "sha256-arvuAOknLfxQ9+GaPNE51CS0DnrUjI67gg24Ks6vgsg=";
  };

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
in
stdenv.mkDerivation {
  pname = "polystrata-qwen4-rdna2";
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
export LD_LIBRARY_PATH="${stdenv.cc.cc.lib}/lib:@out@/libexec/engine/rocm/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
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
mkdir -p "$MODELS" "$PACK"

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
EOF
    substituteInPlace "$out/bin/polystrata-fetch-models" --replace-fail "@out@" "$out"
    chmod +x "$out/bin/polystrata-fetch-models"

    cat > "$out/bin/polystrata-server" <<'EOF'
#!${bash}/bin/bash
set -euo pipefail
STATE_DIR="''${1:-/var/lib/polystrata}"
PORT="''${2:-8080}"
CFG="$STATE_DIR/strata-qwen4-gsq.json"

cat > "$CFG" <<JSON
{
  "exe": "@out@/libexec/strata-poly-wrapped",
  "args": [
    "--model", "$STATE_DIR/models/${shard1Name}",
    "--max-context", "131072",
    "--expert-profile", "$STATE_DIR/pack/qwen4exp-40x256.prof",
    "--kv", "q8_0",
    "--kv-block-cache",
    "--prompt-batch", "512",
    "--stage-mib", "128",
    "--vram-reserve-mib", "384",
    "--any-node",
    "--draft-vocab-file", "@out@/share/polystrata/terminal/data/draft_vocab.bin",
    "--draft-head-q4"
  ],
  "cwd": "@out@/share/polystrata/terminal",
  "tokenizer": "$STATE_DIR/pack/tokenizer",
  "model_name": "qwen4-35b-a3b-gsq-rco-iq3_xxs",
  "display_name": "Qwen4-35B-A3B GSQ-RCO IQ3_XXS",
  "arch": "qwen4exp",
  "backend": "hip",
  "host": "127.0.0.1",
  "port": $PORT,
  "lazy_load": true,
  "conversation_cache_mib": 4096,
  "conversation_cache_disk_dir": "$STATE_DIR/conversations",
  "conversation_cache_disk_mib": 8192,
  "before_load": ["${gpu-queue}/bin/gpu-queue", "turn"],
  "before_load_timeout_s": 300,
  "before_load_strict": true,
  "log": "$STATE_DIR/strata-qwen4-gsq.log"
}
JSON

exec ${pyEnv}/bin/python "@out@/share/polystrata/terminal/serve/server.py" \
  --engine strata \
  --config "$CFG" \
  --port "$PORT"
EOF
    substituteInPlace "$out/bin/polystrata-server" --replace-fail "@out@" "$out"
    chmod +x "$out/bin/polystrata-server"
    runHook postInstall
  '';

  meta = {
    description = "PolyStrata inference server for Qwen4-35B-A3B GSQ-RCO on AMD RDNA2 HIP";
    platforms = [ "x86_64-linux" ];
  };
}
