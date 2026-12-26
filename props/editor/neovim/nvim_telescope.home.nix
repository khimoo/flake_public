{ pkgs, ... }:
{
  local.neovim.nvim_telescope = [
    {
      specs = [ ./nvim_telescope.lua ];
      packages = [ pkgs.ripgrep ];
    }
  ];
}
