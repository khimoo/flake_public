# サーバー名は nvim_lsp.lua が vim.lsp.enable に渡す。
{ lib, pkgs, ... }:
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
  local.neovim.nvim_lsp = [
    {
      specs = [ ./nvim_lsp.lua ];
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
        servers = map (
          p'':
          let
            s = builtins.elemAt p'' 1;
          in
          s
        ) _SERVERS;
      };
    }
  ];
}
