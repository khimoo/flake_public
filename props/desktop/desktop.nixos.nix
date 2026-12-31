# 目的: 自分で操作する PC のデスクトップ（ログイン画面、Niri、オーバーレイとハブ、ロック、トレイ、音、背景、ディスプレイの配置、見た目）。
# 比較・ロールバック用の未使用要素は tests/hosts/test-niri-modular.nix でのみ選ぶ。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  fonts = import ../gui/fonts.nix {
    inherit lib pkgs;
    inherit (config.fonts.fontconfig) defaultFonts;
  };
in
{
  # Home Manager を使わないユーザー（mase）でも DejaVu へ落ちないよう、システム既定のフォントも同じ組にする。
  # 既定の並びは DSL の system_fonts が NixOS に書く。WSL は Home Manager のフォント（fonts）だけを選ぶので、
  # NixOS の既定を変えないよう、desktop_system だけが system_fonts を要求する。
  fonts = {
    inherit (fonts) packages;
    fontconfig.localConf = fonts.rejectFonts;
    fontconfig.aliases = fonts.aliases;
  };
}
