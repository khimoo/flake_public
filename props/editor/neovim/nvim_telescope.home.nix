{ pkgs, ... }:
{
  local.neovim.nvim_telescope = [
    {
      feature = "telescope";
      packages = [ pkgs.ripgrep ];
    }
  ];
}
