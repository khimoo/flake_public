# 手段: 自分用サーバの Alook を使う。ssh でポートを転送して Web UI を開く（クライアントの側。docs/howtouse/cli-tools/alook.md）。
server:
{ lib, pkgs, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
  remotes = "home=${ssh.lan server} home-ts=${ssh.tailnet server}";
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "alook-open";
      runtimeInputs = [
        pkgs.openssh
        pkgs.iproute2
        pkgs.coreutils
        pkgs.util-linux
        pkgs.xdg-utils
      ];
      runtimeEnv = {
        ALOOK_OPEN_REMOTES = remotes;
      };
      text = builtins.readFile ./alook-open.sh;
    })
  ];
}
