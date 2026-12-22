# データ用ディスクの @backup の置き場所。使う機能は、事実の backup_dir からの相対パスを path で絶対パスにする。
{ lib, backup_dir }:
{
  root = backup_dir;
  subvolume = "@backup";
  # 絶対パスと .. は subpath.normalise が拒むので、結果は必ずマウント先の中になる。
  path = child: "${backup_dir}/${lib.removePrefix "./" (lib.path.subpath.normalise child)}";
}
