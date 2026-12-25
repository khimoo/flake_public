{
  lib,
  buildGoModule,
  fetchFromGitHub,
  pkg-config,
  makeWrapper,
  sdl3,
  freetype,
  fontconfig,
}:

buildGoModule (finalAttrs: {
  pname = "ng";
  version = "0.12.0";

  src = fetchFromGitHub {
    owner = "Shougo";
    repo = "ng";
    tag = "v${finalAttrs.version}";
    hash = "sha256-igPZYgQcwaD0Wm9X5Lrq+hPs7Fm/npYWl8HqaoInztw=";
  };
  vendorHash = null;

  # TODO: 上流の ng が Ctrl・Alt と英字の組み合わせでも Shift を Neovim に渡すようになったら削除する。
  # 背景: ng は Ctrl+Shift+N を <C-n> として送るので、Neovim で Ctrl+N と区別できない。
  # 参照: https://github.com/Shougo/ng の internal/input/input.go（ChordKey、v0.18.6 でも同じ）
  patches = [ ./shift-letter.patch ];

  subPackages = [ "cmd/ng" ];
  ldflags = [ "-X main.version=${finalAttrs.version}" ];

  nativeBuildInputs = [
    pkg-config
    makeWrapper
  ];
  buildInputs = [
    sdl3
    freetype
    fontconfig
  ];

  # ほかのテストは Neovim や画面を使うので、パッチを当てたキー変換だけを確かめる。
  checkPhase = ''
    runHook preCheck
    go test ./internal/input
    runHook postCheck
  '';

  # SDL3 は既定で org.freedesktop.ScreenSaver.Inhibit を呼び出して画面消灯とロックを抑止するため、
  # 既定でスクリーンセーバーを許可する（オーバーレイ常駐の draft でも自動消灯を妨げない）。
  postInstall = ''
    install -Dm644 assets/ng.desktop -t "$out/share/applications"
    mkdir -p "$out/share/icons"
    cp -r assets/icons/hicolor "$out/share/icons/"
    wrapProgram "$out/bin/ng" --set-default SDL_VIDEO_ALLOW_SCREENSAVER 1
  '';

  meta = {
    description = "Minimal GUI client for Neovim";
    homepage = "https://github.com/Shougo/ng";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "ng";
  };
})
