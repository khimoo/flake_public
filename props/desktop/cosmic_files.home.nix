# 手段: COSMIC のアプリ（Files とポータルのファイル選択）の書体を、既定のゴシック体に合わせる。
# 設定しないと書体は Open Sans で、漢字と仮名は COSMIC がほかに見つけたフォントになる（docs/howtouse/japanese-fonts.md）。
{ config, lib, ... }:
let
  family = builtins.head config.fonts.fontconfig.defaultFonts.sansSerif;
in
{
  xdg.configFile =
    lib.genAttrs
      [
        "cosmic/com.system76.CosmicTheme.Dark/v2/font"
        "cosmic/com.system76.CosmicTheme.Light/v2/font"
      ]
      (_: {
        text = ''(family: "${family}")'';
      });
}
