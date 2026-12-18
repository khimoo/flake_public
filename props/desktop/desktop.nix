# 目的: 自分で操作する PC のデスクトップ（ログイン画面、Niri、オーバーレイとハブ、ロック、トレイ、音、背景、ディスプレイの配置、見た目）。
# 比較・ロールバック用の未使用要素は tests/hosts/test-niri-modular.nix でのみ選ぶ。
{
  needs = [ "nixos_system" ];
  nixos =
    { fonts }:
    {
      # Home Manager を使わないユーザー（mase）でも DejaVu へ落ちないよう、システム既定のフォントも同じ組にする。
      fonts = {
        inherit (fonts) packages;
        fontconfig.defaultFonts = fonts.default_fonts;
        fontconfig.aliases = fonts.aliases;
      };
    };
}
