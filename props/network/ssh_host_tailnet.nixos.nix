# 手段: 指定したサーバのアカウントへ tailnet 越しに ssh 接続するための Host ブロックを書く。
server: login:
{ lib, ... }:
let
  ssh = import ./ssh.nix { inherit lib; };
in
{
  programs.ssh.extraConfig = ''
    Host ${ssh.tailnet server}
      HostName ${server}
      User ${login}
      IdentityFile ~/${ssh.identity_file}
      StrictHostKeyChecking accept-new
      ConnectTimeout 10
  '';
}
