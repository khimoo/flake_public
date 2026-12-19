# 道具: 画面ロック swaylock。PAM の認証と、暗い見た目の既定（/etc/swaylock/config）を置く。
{ config, ... }:
let
  _lock = [
    "swaylock"
    "-f"
    "--config"
    "/etc/swaylock/config"
  ];
in
{
  local.niri_config.swaylock = [
    {
      binds = [
        (
          (
            "Mod+Alt+L allow-inhibiting=false { spawn "
            + builtins.concatStringsSep " " (map (arg: ("\"" + arg) + "\"") _lock)
          )
          + "; }"
        )
      ];
    }
  ];
}
