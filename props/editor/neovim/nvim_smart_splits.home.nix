# kitty 側の kitten も同じパッケージから置く（gui/kitty.nix）。
{ pkgs, ... }:
{
  local.neovim.nvim_smart_splits = [
    {
      feature = "smart_splits";
      data = {
        smart_splits = {
          plugin = "${pkgs.vimPlugins.smart-splits-nvim}";
        };
      };
    }
  ];
}
