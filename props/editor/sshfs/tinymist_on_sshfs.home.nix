# sshfs 上の文書だけ、tinymist の PDF を手元の tmpfs に出す。
{ lib, pkgs, ... }:
let
  util_linux = import ./util_linux.nix { inherit lib pkgs; };
in
{
  local.neovim.tinymist_on_sshfs = [
    {
      specs = [ ./tinymist_on_sshfs.lua ];
      data = {
        findmnt = util_linux.findmnt;
        fsType = "fuse.sshfs";
      };
    }
  ];
}
