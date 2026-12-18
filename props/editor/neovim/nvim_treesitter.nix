# main ブランチは全パーサを `tree-sitter build`（0.26.1 以上）で手元でコンパイルする。
{ pkgs }:
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "treesitter";
          packages = [
            pkgs.tree-sitter
            pkgs.stdenv.cc
          ];
        };
      }
    ];
}
