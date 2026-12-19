# 手段: スマホから Codex を操作する（happy）。
{ pkgs, ... }:
{
  home.packages = [ (pkgs.callPackage ./happy { }) ];
}
