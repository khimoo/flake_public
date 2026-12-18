# 数式を latex2text で Unicode に近似する。
{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "render_markdown";
          packages = [ pkgs.python3Packages.pylatexenc ];
        };
      }
    ];
}
