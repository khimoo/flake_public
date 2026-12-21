# 手段: 自分用サーバの Quaderno のアーカイブを使う。Quaderno で書いた PDF を、ssh でアーカイブへ送って取り込む（クライアントの側。docs/howtouse/quaderno.md）。
server:
{ lib, host, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
in
{
  local.quaderno.pull = {
    ssh = ssh.tailnet server;
    remote_root = host.quaderno_remote_root or "Document";
  };
}
