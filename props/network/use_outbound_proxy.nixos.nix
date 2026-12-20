# 手段: 自分用サーバを経由し、つながらなければ直結する HTTP プロキシを常駐させ、nix-daemon の取得をそこへ向ける。
# networking.proxy は全ユーザーのセッションにも入るので使わない。
{ lib, pkgs, ... }:
let
  outbound_proxy = import ./outbound_proxy.nix { inherit lib; };
in
{
  systemd.services.outbound-proxy = {
    description = "自分用サーバを経由し、つながらなければ直結する HTTP プロキシ";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.python3} ${./outbound-proxy.py} --listen ${outbound_proxy.http} --socks ${outbound_proxy.socks}";
      DynamicUser = true;
      Restart = "always";
      RestartSec = 1;
      CapabilityBoundingSet = "";
      ProtectHome = true;
      PrivateDevices = true;
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
      ];
    };
  };
  systemd.services.nix-daemon = {
    wants = [ "outbound-proxy.service" ];
    after = [ "outbound-proxy.service" ];
    inherit (outbound_proxy) environment;
  };
}
