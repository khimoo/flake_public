# denops が deno で動く。
{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "skkeleton";
          packages = [ pkgs.deno ];
          data = {
            skkeleton = {
              dictionary = "${pkgs.skk-jisyo-dict}";
            };
          };
        };
      }
    ];
}
