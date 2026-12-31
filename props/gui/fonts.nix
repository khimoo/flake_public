# 手段: GUI のフォントの選び方。既定のフォントの並びは gui.dsl の font_preference が決め、ここではその並びから
# 端末のフォント、パッケージ、見つからないフォント名の置き換えを公開する。設定は出さず、gui と desktop が出す。
# defaultFonts は、読む側の構成の fonts.fontconfig.defaultFonts（DSL の font_preference と system_font_preference が決める）。
{
  lib,
  pkgs,
  defaultFonts,
}:
let
  # Fontconfig 付属の 40-nonlatin.conf / 45-latin.conf に未登録のため 49-sansserif.conf で sans-serif に落ちてしまう明朝・等幅名。
  # 本物が入っていない環境でのみ既定の serif / monospace へ逃がす（accept）。
  serifFamilies = [
    "Yu Mincho"
    "YuMincho"
    "游明朝"
    "游明朝体"
    "Hiragino Mincho ProN"
    "Hiragino Mincho Pro"
    "ヒラギノ明朝 ProN"
    "ヒラギノ明朝 Pro"
    "MS Mincho"
    "MS PMincho"
    "ＭＳ Ｐ明朝"
    "BIZ UDMincho"
    "BIZ UDPMincho"
  ];
  monoFamilies = [
    "Menlo"
    "Monaco"
    "Cascadia Code"
    "Lucida Console"
    "Fira Code"
    "Source Code Pro"
  ];
  cjkFamilies = [
    "Noto Sans CJK"
    "Noto Sans Mono CJK"
    "Noto Serif CJK"
  ];
  excludedFamilies = [
    "IBM Plex Sans SC"
    "IBM Plex Sans TC"
  ]
  ++ lib.concatMap (family: [
    "${family} SC"
    "${family} TC"
    "${family} HK"
  ]) cjkFamilies;
in
{
  # Noto CJK は JP と他地域の書体が同じ TTC に入っている。
  rejectFonts = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <selectfont>
        <rejectfont>
          ${lib.concatMapStringsSep "\n" (family: ''
            <pattern><patelt name="family"><string>${family}</string></patelt></pattern>
          '') excludedFamilies}
        </rejectfont>
      </selectfont>
    </fontconfig>
  '';
  terminal_font = {
    package = pkgs.plemoljp-nf;
    name = builtins.head defaultFonts.monospace;
  };
  packages = [
    pkgs.ibm-plex
    pkgs.plemoljp-nf
    pkgs.ipafont
    pkgs.ipaexfont
    pkgs.noto-fonts
    pkgs.noto-fonts-cjk-sans
    pkgs.noto-fonts-cjk-serif
    pkgs.noto-fonts-color-emoji
  ];
  # system-ui が weak だと、Fontconfig 付属の CJK 候補が日本語フォントより優先される。
  aliases = {
    system-ui = {
      binding = "strong";
      prefer = defaultFonts.sansSerif;
    };
  }
  // lib.genAttrs serifFamilies (_: {
    binding = "same";
    accept = defaultFonts.serif;
  })
  // lib.genAttrs monoFamilies (_: {
    binding = "same";
    accept = defaultFonts.monospace;
  });
  # Fontconfig は alias を記述順に適用する。
  alias_order = [ "system-ui" ] ++ serifFamilies ++ monoFamilies;
}
