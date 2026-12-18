# 利用目的（趣味）: ピアノを練習する。
{ pkgs, inputs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = inputs.piano-rhythm.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
      }
    ];
}
