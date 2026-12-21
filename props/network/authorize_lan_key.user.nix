# 手段: 自宅やクラウドのホストどうしの ssh の公開鍵（持ち主の値 lan_public_key）を、このアカウントの authorized_keys に入れる。
name:
{ config, ... }:
{
  users.users.${name}.openssh.authorizedKeys.keys = [ config.local.owner.lan_public_key ];
}
