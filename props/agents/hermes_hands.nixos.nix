# 手段: 常駐する Hermes が、専用の鍵でほかのホストへ tailnet 越しに入るための Host ブロックを書く（Hermes の側）。
target: login:
{ lib, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
in
{
  programs.ssh.extraConfig = ''
    Host ${ssh.tailnet target}
      HostName ${target}
      User ${login}
      IdentityFile ~/.ssh/id_hermes
      IdentitiesOnly yes
      StrictHostKeyChecking accept-new
      ConnectTimeout 10
  '';
}
