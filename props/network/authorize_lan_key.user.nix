# 手段: 自宅やクラウドのホストどうしの ssh の公開鍵（持ち主の値 lan_public_key）を、このアカウントの authorized_keys に入れる。
{ owner, user, ... }:
{
  users.users.${user.name}.openssh.authorizedKeys.keys = [ owner.lan_public_key ];
}
