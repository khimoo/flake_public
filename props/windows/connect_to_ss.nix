# 手段: ss の会社 PC に接続する。デスクトップの Windows VM の中で MotionPro（VPN）を動かし、RDP で会社 PC に入る。
{ pkgs }:
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    let
      dispatcher = pkgs.writeShellApplication {
        name = "work-vpn-tethering-route";
        runtimeInputs = [
          pkgs.iproute2
          pkgs.getent
          pkgs.gawk
          pkgs.coreutils
        ];
        text = (builtins.readFile ../../modules/nixos/work-vpn-tethering-route.sh);
      };
    in
    {
      networking.networkmanager.dispatcherScripts = [
        {
          source = "${dispatcher}/bin/work-vpn-tethering-route";
          type = "basic";
        }
      ];
    };
}
