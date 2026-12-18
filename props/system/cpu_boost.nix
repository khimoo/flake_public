# 手段: CPU の標準の boost（定格を超えるクロック）を常に許可する。起動時に止まっていても、起動後にカーネルから許可し直す。
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    {
      systemd.services.cpu-boost = {
        description = "Allow CPU boost";
        wantedBy = [ "multi-user.target" ];
        unitConfig = {
          ConditionPathExists = "/sys/devices/system/cpu/cpufreq/boost";
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = "echo 1 > /sys/devices/system/cpu/cpufreq/boost";
      };
    };
}
