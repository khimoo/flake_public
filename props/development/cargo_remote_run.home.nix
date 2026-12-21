# `cargo remote-run`: 自分用サーバの作業場所（serve_workspace）で build し、手元で実行する。
# cargo は devShell のものを、nix はシステムのものを使うので入れない。
server:
{ lib, pkgs, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "cargo-remote-run";
      runtimeInputs = [
        pkgs.openssh
        pkgs.rsync
        pkgs.coreutils
        pkgs.gnugrep
      ];
      runtimeEnv = {
        CARGO_REMOTE_RUN_HOST = ssh.tailnet server;
      };
      text = builtins.readFile ./cargo-remote-run.sh;
    })
  ];
}
