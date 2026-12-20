# WSL が既定でログインするアカウントを、この規則を選んだユーザーにする。二人が選ぶと option の値が衝突して評価が止まる。
{ user, ... }:
{
  wsl.defaultUser = user.name;
}
