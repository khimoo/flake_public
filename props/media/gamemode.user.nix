# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
{ user, ... }:
# GameMode の polkit ルールがパスワードなしで GPU クロックや優先度を変えられるようにする。
{
  users.users.${user.name}.extraGroups = [ "gamemode" ];
}
