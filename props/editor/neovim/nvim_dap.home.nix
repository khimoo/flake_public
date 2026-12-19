{ lib, pkgs, ... }:
{
  local.neovim.nvim_dap = [
    {
      feature = "dap";
      data = {
        dap = {
          python = lib.getExe' pkgs.python-debugpy "python";
        };
      };
    }
  ];
}
