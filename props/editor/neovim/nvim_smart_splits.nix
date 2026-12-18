# kitty 側の kitten も同じパッケージから置く（gui/kitty.nix）。
{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "smart_splits";
          data = {
            smart_splits = {
              plugin = "${pkgs.vimPlugins.smart-splits-nvim}";
            };
          };
        };
      }
    ];
}
