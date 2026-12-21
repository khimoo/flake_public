# 手段: 指定したサーバのアカウントへ LAN で ssh 接続するための Host ブロックを書く。
server: login:
{ lib, ... }:
let
  ssh = import ./ssh.nix { inherit lib; };
  short = ssh.short server;
in
{
  programs.ssh.extraConfig = ''
    Host ${short} ${server} ${server}.local
      HostName ${server}.local
      User ${login}
      IdentityFile ~/${ssh.identity_file}
      StrictHostKeyChecking accept-new
      ConnectTimeout 10
  '';
}
