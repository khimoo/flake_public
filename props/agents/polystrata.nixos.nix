# PolyStrata を動かす規則（local_llm と local_llm_wsl）に共通のユーザーとサービス。
{ config, lib, ... }:
let
  inherit (config.local.polystrata) package port;
  stateDir = "/var/lib/polystrata";
in
{
  options.local.polystrata = {
    package = lib.mkOption {
      type = lib.types.package;
      description = "動かす PolyStrata（./polystrata）";
    };
    port = lib.mkOption {
      type = lib.types.port;
      description = "サーバが 127.0.0.1 で待つポート";
    };
  };

  config = {
    users.users.polystrata = {
      isSystemUser = true;
      group = "polystrata";
      home = stateDir;
    };
    users.groups.polystrata = { };

    systemd.services.polystrata = {
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        User = "polystrata";
        Group = "polystrata";
        StateDirectory = "polystrata";
        StateDirectoryMode = "0750";
        ExecStartPre = "${package}/bin/polystrata-fetch-models ${stateDir}";
        ExecStart = "${package}/bin/polystrata-server ${stateDir} ${toString port}";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
