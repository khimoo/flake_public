# 手段: 自宅のホストどうしの ssh に使う鍵（全ホストで共通）を、connect_ssh の Host ブロックが読む場所に置く。
# 公開鍵は authorize_lan_key が、ログインを受け付けるアカウントの authorized_keys に入れる。
{
  lib,
  selections,
  user,
  ...
}:
let
  lan_ssh_key = import ./lan_ssh_key.nix { inherit lib selections user; };
in
{
  local.secrets.lan_ssh_key = [
    {
      secret = "lan_ssh_key";
      path = lan_ssh_key.path;
      mode = "600";
    }
  ];
}
