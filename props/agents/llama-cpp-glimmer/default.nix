# Muse Glimmer 1.5 を読める llama.cpp。
# TODO: nixpkgs の llama-cpp が b13489 以降（トークナイザ inkling2）で、
#       https://github.com/ggml-org/llama.cpp/pull/35153（画像入力）を含む版になったら、
#       このディレクトリを消して ../llama-cpp-vulkan を使う。
{
  lib,
  fetchurl,
  llama-cpp,
  python3,
  runCommand,
}:
let
  rev = "f863e4313525bee97d44bd79749cb347f129d511";
  # 評価中に sources.json を読むので、fetchFromGitHub（ビルド時の取得）にすると IFD になる。
  src = builtins.fetchTarball {
    url = "https://github.com/ggml-org/llama.cpp/archive/${rev}.tar.gz";
    sha256 = "sha256-pQ/ShzwzbTsA6EIdKGMMF+0EQMdezrWBC8+iNvt6g5c=";
  };
  # Vulkan のシェーダーは実行時に Shaderc でコンパイルされる。上流はビルド中に Shaderc をダウンロードするので、
  # 上流の .devops/nix/package.nix と同じ方法で先に渡す。nixpkgs の shaderc 2026.1 は上流の要求（v2026.4）より古い。
  shadercArchives = lib.mapAttrs (_: source: fetchurl source) (
    lib.importJSON "${src}/ggml/src/ggml-vulkan/cmake/shaderc/sources.json"
  );
  shadercSources = runCommand "ggml-vulkan-shaderc-sources" { } ''
    unpack() {
      mkdir -p "$2"
      tar -xzf "$1" --strip-components=1 -C "$2"
    }
    unpack ${shadercArchives.shaderc} "$out"
    unpack ${shadercArchives.glslang} "$out/third_party/glslang"
    unpack ${shadercArchives.spirv-tools} "$out/third_party/spirv-tools"
    unpack ${shadercArchives.spirv-headers} "$out/third_party/spirv-headers"
  '';
in
(llama-cpp.override { vulkanSupport = true; }).overrideAttrs (old: {
  version = "master-${builtins.substring 0 7 rev}";
  inherit src;
  # 上流が Web UI を tools/ui から移したので、nixpkgs の npm の手順は使えない。API だけを使うので外す。
  npmDeps = null;
  nativeBuildInputs =
    builtins.filter (
      p:
      !builtins.elem (lib.getName p) [
        "nodejs"
        "nodejs-slim"
        "npm-config-hook"
      ]
    ) old.nativeBuildInputs
    ++ [ python3 ];
  preConfigure = "";
  cmakeFlags = old.cmakeFlags ++ [
    "-DLLAMA_BUILD_UI=OFF"
    "-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSources}"
  ];
})
