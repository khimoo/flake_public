{ pkgs, ... }:
{
  local.neovim.nvim_rust = [
    {
      feature = "rust";
      data = {
        rust = {
          codelldb = "${pkgs.vscode-extensions.vadimcn.vscode-lldb}/share/vscode/extensions/vadimcn.vscode-lldb/adapter/codelldb";
        };
      };
    }
  ];
}
