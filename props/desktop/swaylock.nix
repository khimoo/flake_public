# 道具: 画面ロック swaylock。PAM の認証と、暗い見た目の既定（/etc/swaylock/config）を置く。
{ }:
let
  _lock = [
    "swaylock"
    "-f"
    "--config"
    "/etc/swaylock/config"
  ];
in
{
  lock_command = builtins.concatStringsSep " " _lock;
}
