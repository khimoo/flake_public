{ pkgs, ... }:
{
  local.neovim.nvim_direnv = [
    {
      feature = "direnv";
      packages = [ pkgs.direnv ];
    }
  ];
}
