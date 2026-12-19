# denops が deno で動く。
{ pkgs, ... }:
{
  local.neovim.nvim_skkeleton = [
    {
      feature = "skkeleton";
      packages = [ pkgs.deno ];
      data = {
        skkeleton = {
          dictionary = "${pkgs.skk-jisyo-dict}";
        };
      };
    }
  ];
}
