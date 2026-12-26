# 数式を latex2text で Unicode に近似する。
{ pkgs, ... }:
{
  local.neovim.nvim_render_markdown = [
    {
      specs = [ ./nvim_render_markdown.lua ];
      packages = [ pkgs.python3Packages.pylatexenc ];
    }
  ];
}
