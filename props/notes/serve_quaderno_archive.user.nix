# 目的: Quaderno の文書を受け取るアーカイブと、取り込みの記録を持つ（サーバの側。docs/architecture/quaderno.md）。
# 記録をサーバの1か所に置くので、どのホストのクライアントが Quaderno を見つけても、同じ改訂を二度取り込まない。
name: backup_dir: quaderno_archive:
{ config, lib, ... }:
let
  archive = (import ../system/backup_storage.nix { inherit lib backup_dir; }).path quaderno_archive;
  # アーカイブの置き場所は設定の値として遅延評価されるので、ここで config を引いてもモジュール読み込みでは評価されない。
  rule =
    if !lib.hasPrefix "/" archive then
      throw "quaderno: archive must be an absolute path"
    else if lib.hasPrefix "/home/" archive && !lib.hasPrefix "${config.users.users.${name}.home}/" archive then
      throw "quaderno: archive points to another user's home"
    else
      "d ${archive} 0755 ${name} users -";
in
{
  systemd.tmpfiles.rules = [ rule ];
}
