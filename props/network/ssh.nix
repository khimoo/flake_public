# 手段: ホスト間の ssh 接続で共有する鍵パスと接続名（LAN: <短い名前>, tailnet: <短い名前>-ts）。
{ lib }:
let
  identity_file = ".ssh/id_lan";
  short = lib.removePrefix "nixos-";
in
{
  inherit identity_file short;
  lan = host: short host;
  tailnet = host: "${short host}-ts";
  key_path = user: "${user.home}/${identity_file}";
}
