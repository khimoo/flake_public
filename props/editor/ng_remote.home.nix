# `ng-remote`: 自分用サーバの作業場所（serve_workspace）を sshfs でマウントし、手元の ng で開く。
# fusermount3 は programs.fuse.enable が /run/wrappers/bin に置く setuid wrapper を使うため deps に入れない。
server:
{ lib, pkgs, ... }:
let
  ng = import ./ng.nix { inherit pkgs; };
  ssh = import ../network/ssh.nix { inherit lib; };
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "ng-remote";
      runtimeInputs = [
        ng.package
        pkgs.sshfs
        pkgs.openssh
        pkgs.util-linux
        pkgs.coreutils
      ];
      runtimeEnv = {
        NG_REMOTE_HOST = ssh.tailnet server;
        NG_REMOTE_LUA = pkgs.writeText "ng-remote.lua" (builtins.readFile ./ng-remote.lua);
      };
      text = builtins.readFile ./ng-remote.sh;
    })
  ];
}
