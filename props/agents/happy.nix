# 手段: スマホから Codex を操作する（happy）。
{ pkgs }:
{
  home =
    { }:
    {
      home.packages = [ (pkgs.callPackage ../../packages/happy { }) ];
    };
}
