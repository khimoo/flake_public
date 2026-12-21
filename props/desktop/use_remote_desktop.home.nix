# 目的: 自分用サーバの GUI アプリを、waypipe と ssh で手元の画面に出す（docs/howtouse/tailscale.md）。
server:
{ lib, pkgs, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
  target = ssh.tailnet server;
  helper = pkgs.writeShellApplication {
    name = "remote-desktop";
    runtimeInputs = [
      pkgs.openssh
      pkgs.waypipe
    ];
    text = lib.concatStrings [
      ''
        options=(--xwls)
        if [[ "''${1:-}" == --video ]]; then
            options+=(--video h264)
            shift
        fi

        case "''${1:-}" in
            ""|-*)
                echo 'usage: remote-desktop [--video] <command> [args...]' >&2
                exit 2
                ;;
        esac

        # ssh はコマンドと引数を連結してリモートのシェルへ渡す。
        printf -v remote_command '%q ' "$@"
        exec waypipe "''${options[@]}" ssh ''
      target
      " \"$remote_command\"\n"
    ];
  };
in
{
  home.packages = [ helper ];
}
