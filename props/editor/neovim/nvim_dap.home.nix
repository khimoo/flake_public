{ lib, pkgs, ... }:
{
  local.neovim.nvim_dap = [
    {
      specs = [ ./nvim_dap.lua ];
      data = {
        python = lib.getExe' pkgs.python-debugpy "python";
      };
    }
  ];
}
