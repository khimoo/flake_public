# RustOwl と対応する Neovim のプラグインは、同じ固定した flake から取る（overlays/neovim-tools.nix）。
# 配布が x86_64-linux だけ。
{ lib, pkgs }:
{
  needs = [ "x86_64_linux" ];
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "rustowl";
          data = {
            rustowl = {
              command = lib.getExe' pkgs.rustowl-locked "rustowl";
              plugin = "${pkgs.rustowl-nvim-locked}";
            };
          };
        };
      }
    ];
}
