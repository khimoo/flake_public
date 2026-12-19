# Super 単押しのリリースバインドとオーバーレイ（niri_overlay）を持つ khimoo/niri の overlay ブランチを使う。
{ inputs, pkgs }:
{
  package = inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.default;
}
