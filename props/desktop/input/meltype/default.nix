{
  lib,
  stdenv,
  fetchurl,
  unzip,
  cmake,
  autoPatchelfHook,
  makeWrapper,
  fcitx5,
  fontconfig,
  icu,
  openssl,
  zlib,
  libx11,
  libice,
  libsm,
  libxcursor,
  libxext,
  libxi,
  libxrandr,
}:

# Meltype (https://github.com/meltype/Meltype) の fcitx5 版。
# 本体 (libMeltypeNative.so、.NET NativeAOT)・変換の辞書・Zenzai の llama-server とモデル・設定アプリは
# 上流のビルド済み zip をそのまま使い、fcitx5 のアドオンだけは nixpkgs の fcitx5 に合わせて同じ版のソースからビルドする。
# 上流の zip のアドオンは Ubuntu 24.04 の fcitx5 向けで、本体の場所 /opt/meltype が埋め込まれているため。
let
  version = "2.0.0";
  raw = path: "https://raw.githubusercontent.com/meltype/Meltype/v${version}/${path}";
  addonSrc = {
    cpp = fetchurl {
      url = raw "linux/fcitx5/meltype.cpp";
      hash = "sha256-9zNc+13EYVmjWtiIQvfhmKl6Gppn3lbZJ2j9MxiQcFo=";
    };
    cmake = fetchurl {
      url = raw "linux/fcitx5/CMakeLists.txt";
      hash = "sha256-frUOUVyMAg7Ig9Q+lJXZHLFqisA36hi/8OvRrOEY+Rs=";
    };
  };
in
stdenv.mkDerivation {
  pname = "meltype";
  inherit version;

  src = fetchurl {
    url = "https://github.com/meltype/Meltype/releases/download/v${version}/Meltype-${version}-linux.zip";
    hash = "sha256-L1sbqrrG1WdUisRpyo/9OC4CgvwFwb6uMRIEyxgViCs=";
  };
  sourceRoot = "Meltype-linux";

  nativeBuildInputs = [
    unzip
    cmake
    autoPatchelfHook
    makeWrapper
  ];
  # stdenv.cc.cc.lib: llama-server の libstdc++。fontconfig: 設定アプリの libSkiaSharp.so
  buildInputs = [
    fcitx5
    fontconfig
    stdenv.cc.cc.lib
    zlib
  ];
  # 設定アプリ (Avalonia) が dlopen で読むもの。autoPatchelfHook は実行ファイルの RUNPATH にだけ足す
  runtimeDependencies = map lib.getLib [
    icu
    openssl
    fontconfig
    libx11
    libice
    libsm
    libxcursor
    libxext
    libxi
    libxrandr
  ];

  # cmake はアドオンのビルドだけに使う (buildPhase の中で呼ぶ)
  dontUseCmakeConfigure = true;

  buildPhase = ''
    runHook preBuild
    mkdir addon
    cp ${addonSrc.cpp} addon/meltype.cpp
    cp ${addonSrc.cmake} addon/CMakeLists.txt
    cp fcitx5/meltype.conf fcitx5/meltype-addon.conf addon/
    # 選んでいる文節を Wayland のアプリにも見せる (パッチの中のコメント)
    patch -d addon -p1 < ${./selected-clause-cursor.patch}
    # keyd が出す「かな」キーを半角/全角として扱う (input.dsl の ime_toggle_key)
    patch -d addon -p1 < ${./kana-as-hankaku.patch}
    cmake -S addon -B addon/build -DCMAKE_BUILD_TYPE=Release -DMELTYPE_DIR="$out/lib/meltype" \
      -DCMAKE_INSTALL_PREFIX="$out" -DCMAKE_INSTALL_LIBDIR=lib
    cmake --build addon/build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    dir="$out/lib/meltype"
    mkdir -p "$dir"
    cp -R libMeltypeNative.so meltype.dic meltype-settings libSkiaSharp.so libHarfBuzzSharp.so icon.png zenzai \
      LICENSE THIRD-PARTY-NOTICES.md MOZC-LICENSE.txt MOZC-UT-NOTICE.txt "$dir/"
    chmod 755 "$dir/meltype-settings" "$dir/zenzai/llama-server"
    # Zenzai は CPU だけで動かす。既定では GPU を使い、gpu-queue を通らずにゲームや AI と VRAM を取り合う。
    # GPU のバックエンドが無ければ、本体は既定の設定で CPU を選ぶ (ZenzaiConverter の HasGpu)
    rm "$dir/zenzai/libggml-vulkan.so"

    # fcitx5-with-addons は lib/fcitx5 と share/fcitx5 を読む
    cmake --install addon/build

    mkdir -p "$out/bin" "$out/share/applications"
    ln -s "$dir/meltype-settings" "$out/bin/meltype-settings"
    sed "s|@DIR@|$dir|g" ibus-setup-meltype.desktop > "$out/share/applications/meltype-settings.desktop"
    runHook postInstall
  '';

  # 本体は ICU と OpenSSL を dlopen で探す。ICU が無いと起動時に、OpenSSL が無いと Zenzai を起動するときに、fcitx5 ごと落ちる。
  # dlopen は呼んだ .so の RUNPATH も見るので、そこに足す。
  # 設定アプリは既定のフォントを fc-match で選び、fc-match が無いと Noto Sans CJK JP を探して、無ければ起動時に落ちる。
  postFixup = ''
    patchelf --add-rpath "${
      lib.makeLibraryPath [
        icu
        openssl
      ]
    }" "$out/lib/meltype/libMeltypeNative.so"
    wrapProgram "$out/lib/meltype/meltype-settings" --suffix PATH : ${lib.getBin fontconfig}/bin
  '';

  meta = {
    description = "Japanese input method that tells English from romaji (fcitx5 addon)";
    homepage = "https://github.com/meltype/Meltype";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [
      binaryNativeCode
      fromSource
    ];
  };
}
