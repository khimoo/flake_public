# 手段: このホストで動かす Web UI の門番。tailnet の側だけに門番のポートを開け、名前（Host）で Web UI を選び、
# 接続元の端末を tailscale whois で調べて、許した端末だけを 127.0.0.1 の Web UI へ渡す（docs/architecture/tailnet-web.md）。
# Web UI を足すのは serve_* の側で、services.caddy.virtualHosts に http://<名前>:<門番のポート> を書く。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  tailscale = import ./tailscale.nix { };
  tailnet_web = import ./tailnet_web.nix { inherit lib; };
  port = tailnet_web.gate_port;
  auth = pkgs.callPackage ../../projects/tailnet-gate { };
in
{
  options.local.tailnet_gate.allow = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = { };
    description = "サービスごとに門番が許可する tailnet 端末名（use_* 規則が has で追加する）";
  };

  config = {
    networking.firewall.interfaces.${tailscale.interface}.allowedTCPPorts = [ port ];
    # 名前の合わない要求（IP で直接来たもの、ほかの名前に向け直されたもの）は通さない。
    services.caddy.virtualHosts."http://:${toString port}" = {
      extraConfig = ''
        respond 403
      '';
    };
    systemd.services.tailnet-gate-auth = {
      description = "tailnet の門番: 接続元の端末を調べる";
      wantedBy = [ "multi-user.target" ];
      after = [ "tailscaled.service" ];
      serviceConfig = {
        ExecStart = lib.concatStrings [
          auth
          (
            ((("/bin/tailnet-gate-auth --listen " + tailnet_web.auth) + " --self ") + config.networking.hostName)
            + " --tailscale "
          )
          (lib.getExe' pkgs.tailscale "tailscale")
        ];
        DynamicUser = true;
        Restart = "on-failure";
      };
    };
  };
}
