# 目的: 自分用サーバとして、Alook（エージェントを動かす Web UI）を公開する（サーバの側。docs/howtouse/cli-tools/alook.md）。
# alook-app の版を固定しているのは x86_64-linux の配布物だけ。
{ pkgs, ... }:
{
  home.packages = [ (pkgs.callPackage ./alook { }) ];
}
