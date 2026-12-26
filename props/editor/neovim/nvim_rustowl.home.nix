# RustOwl と対応する Neovim のプラグインは、同じ固定した flake から取る（overlays/neovim-tools.nix）。
# 配布が x86_64-linux だけ。
{ lib, pkgs, ... }:
{
  local.neovim.nvim_rustowl = [
    {
      specs = [ ./nvim_rustowl.lua ];
      data = {
        command = lib.getExe' pkgs.rustowl-locked "rustowl";
        plugin = "${pkgs.rustowl-nvim-locked}";
      };
    }
  ];
}
