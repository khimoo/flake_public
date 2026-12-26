# main ブランチは全パーサを `tree-sitter build`（0.26.1 以上）で手元でコンパイルする。
{ pkgs, ... }:
{
  local.neovim.nvim_treesitter = [
    {
      specs = [ ./nvim_treesitter.lua ];
      packages = [
        pkgs.tree-sitter
        pkgs.stdenv.cc
      ];
    }
  ];
}
