{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "direnv";
          packages = [ pkgs.direnv ];
        };
      }
    ];
}
