# 手段: ONLYOFFICE に渡す日本語のフォント。ONLYOFFICE は Fontconfig の設定を読まず、パッケージに入れたフォントのファイルだけを使う。
{ pkgs, ... }:
let
  # 全部の太さを入れると、ONLYOFFICE は漢字と仮名の代わりの書体に Thin を選ぶ。
  japaneseFonts = pkgs.runCommand "onlyoffice-japanese-fonts" { } ''
    install -Dm444 -t $out/share/fonts \
      ${pkgs.ibm-plex.sans-jp}/share/fonts/opentype/IBMPlexSansJP-{Regular,Bold}.otf \
      ${pkgs.ipaexfont}/share/fonts/truetype/ipaexm.ttf
  '';
in
{
  local.gui_apps.onlyoffice.pkg = pkgs.onlyoffice-desktopeditors.override {
    # extraFontPackages は足すだけで、全地域の Noto CJK が残る。
    noto-fonts-cjk-sans = japaneseFonts;
  };
}
