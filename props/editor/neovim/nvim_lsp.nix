# サーバー名は lua/features/lsp.lua が vim.lsp.enable に渡す。
{ lib, pkgs }:
let
  _SERVERS = [
    [
      "basedpyright"
      "basedpyright"
    ]
    [
      "ruff"
      "ruff"
    ]
    [
      "lua-language-server"
      "lua_ls"
    ]
    [
      "nil"
      "nil_ls"
    ]
    [
      "tinymist"
      "tinymist"
    ]
    [
      "marksman"
      "marksman"
    ]
  ];
in
{
  writes =
    { neovim }:
    [
      {
        target = "neovim";
        value = {
          feature = "lsp";
          packages =
            map (
              p:
              let
                p' = builtins.elemAt p 0;
              in
              (lib.getAttrFromPath (lib.splitString "." p') pkgs)
            ) _SERVERS
            ++ [ pkgs.nixfmt ];
          data = {
            lsp = {
              servers = map (
                p'':
                let
                  s = builtins.elemAt p'' 1;
                in
                s
              ) _SERVERS;
            };
          };
        };
      }
    ];
}
