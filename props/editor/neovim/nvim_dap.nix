{ lib, pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "dap";
          data = {
            dap = {
              python = lib.getExe' pkgs.python-debugpy "python";
            };
          };
        };
      }
    ];
}
