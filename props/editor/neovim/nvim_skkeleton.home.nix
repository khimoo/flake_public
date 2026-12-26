# denops が deno で動く。
{ pkgs, ... }:
{
  local.neovim.nvim_skkeleton = [
    {
      specs = [ ./nvim_skkeleton.lua ];
      packages = [ pkgs.deno ];
      data = {
        dictionary = "${pkgs.skk-jisyo-dict}";
      };
    }
  ];
}
