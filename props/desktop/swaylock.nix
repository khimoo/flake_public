# 道具: 画面ロック swaylock。PAM の認証と、暗い見た目の既定（/etc/swaylock/config）を置く。
let
  _lock = [
    "swaylock"
    "-f"
    "--config"
    "/etc/swaylock/config"
  ];
in
{
  needs = [ "nixos_system" ];
  public =
    { }:
    {
      lock_command = builtins.concatStringsSep " " _lock;
    };
  nixos =
    { }:
    {
      security.pam.services.swaylock = { };
      environment.etc."swaylock/config".text = ''
        color=1e1e2e
        show-failed-attempts
        ignore-empty-password
      '';
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          binds = [
            (
              (
                "Mod+Alt+L allow-inhibiting=false { spawn "
                + builtins.concatStringsSep " " (map (arg: ("\"" + arg) + "\"") _lock)
              )
              + "; }"
            )
          ];
        };
      }
    ];
}
