{ pkgs, ... }:
{
  local.neovim.nvim_rust = [
    {
      specs = [ ./nvim_rust.lua ];
      data = {
        codelldb = "${pkgs.vscode-extensions.vadimcn.vscode-lldb}/share/vscode/extensions/vadimcn.vscode-lldb/adapter/codelldb";
      };
    }
  ];
}
