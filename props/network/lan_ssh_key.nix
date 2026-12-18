# 手段: 自宅のホストどうしの ssh に使う鍵（全ホストで共通）を、connect_ssh の Host ブロックが読む場所に置く。
# 公開鍵は authorize_lan_key が、ログインを受け付けるアカウントの authorized_keys に入れる。
{
  public =
    { user, connect_ssh }:
    {
      path = (user.home + "/") + connect_ssh.identity_file;
    };
  writes =
    { lan_ssh_key, secrets }:
    [
      {
        target = "secrets";
        value = {
          secret = "lan_ssh_key";
          path = lan_ssh_key.path;
          mode = "600";
        };
      }
    ];
}
