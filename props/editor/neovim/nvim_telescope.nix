{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "telescope";
          packages = [ pkgs.ripgrep ];
        };
      }
    ];
}
