# sshfs 上の文書だけ、tinymist の PDF を手元の tmpfs に出す判定に使う値を Neovim に渡す。
# 値を読むのは nvim_lsp が有効にする Lua。
{ lib, pkgs, ... }:
let
  util_linux = import ./util_linux.nix { inherit lib pkgs; };
in
{
  local.neovim.tinymist_on_sshfs = [
    {
      data = {
        lsp = {
          tinymistOutput = {
            findmnt = util_linux.findmnt;
            fsType = "fuse.sshfs";
          };
        };
      };
    }
  ];
}
