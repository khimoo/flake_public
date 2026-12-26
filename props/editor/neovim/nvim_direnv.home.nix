{ pkgs, ... }:
{
  local.neovim.nvim_direnv = [
    {
      specs = [ ./nvim_direnv.lua ];
      packages = [ pkgs.direnv ];
    }
  ];
}
