# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
{ pkgs }:
{
  packages = [
    pkgs.gamemode
    pkgs.mangohud
    pkgs.numactl
  ];
}
