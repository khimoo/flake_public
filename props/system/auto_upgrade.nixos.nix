# 利用目的: リモート flake の main から毎日自動で nixos-rebuild switch を実行する（docs/howtouse/gce-offload.md）。
{ config, ... }:
{
  system.autoUpgrade = {
    enable = true;
    flake = (config.local.owner.flake_repo + "#") + config.networking.hostName;
    dates = "03:00";
    randomizedDelaySec = "15min";
    allowReboot = false;
  };
}
