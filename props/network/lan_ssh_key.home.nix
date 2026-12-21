# 手段: 自宅のホストどうしの ssh に使う鍵（全ホストで共通）を、Host ブロックが読む場所に置く。
# 公開鍵は authorize_lan_key が、ログインを受け付けるアカウントの authorized_keys に入れる。
{
  config,
  lib,
  ...
}:
let
  ssh = import ./ssh.nix { inherit lib; };
in
{
  local.secrets.lan_ssh_key = [
    {
      secret = "lan_ssh_key";
      path = ssh.key_path config.home.homeDirectory;
      mode = "600";
    }
  ];
}
