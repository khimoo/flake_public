# 道具: 画面ロック swaylock。PAM の認証と、暗い見た目の既定（/etc/swaylock/config）を置く。
{ config, ... }:
{
  security.pam.services.swaylock = { };
  environment.etc."swaylock/config".text = ''
    color=1e1e2e
    show-failed-attempts
    ignore-empty-password
  '';
}
