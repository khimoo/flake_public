# 目的: Quaderno の文書を受け取るアーカイブと、取り込みの記録を持つ（サーバの側。docs/architecture/quaderno.md）。
# 記録をサーバの1か所に置くので、どのホストのクライアントが Quaderno を見つけても、同じ改訂を二度取り込まない。
{
  lib,
  host,
  user,
  ...
}:
let
  # 設定を返す前に、アーカイブの置き場所を確かめる。
  validated =
    user: host: settings:
    let
      archive = host.quaderno_archive;
    in
    if !lib.hasPrefix "/" archive then
      throw "quaderno: archive must be an absolute path"
    else if lib.hasPrefix "/home/" archive && !lib.hasPrefix "${user.home}/" archive then
      throw "quaderno: archive points to another user's home"
    else
      settings;
in
validated user host {
  systemd.tmpfiles.rules = [ "d ${host.quaderno_archive} 0755 ${user.name} users -" ];
}
