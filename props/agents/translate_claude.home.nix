{ pkgs, ... }:
{
  # 設定 repo の claude/settings.json が PATH から呼ぶ。
  home.packages = [ (pkgs.callPackage ../../projects/plamo-translate { }) ];
}
