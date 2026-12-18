# 利用目的（趣味）: 絵や図を描く。
{ pkgs, inputs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.krita;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = inputs.rnote.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
      }
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.mypaint;
        };
      }
    ];
}
