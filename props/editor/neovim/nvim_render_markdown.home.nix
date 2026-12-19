# 数式を latex2text で Unicode に近似する。
{ pkgs, ... }:
{
  local.neovim.nvim_render_markdown = [
    {
      feature = "render_markdown";
      packages = [ pkgs.python3Packages.pylatexenc ];
    }
  ];
}
