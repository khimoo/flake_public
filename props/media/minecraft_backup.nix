{ lib, pkgs }:
{
  user_nixos =
    { user, host }:
    {
      systemd.tmpfiles.rules = [ "d ${dirOf host.minecraft_repo} 0755 ${user.name} users -" ];
    };
  home =
    {
      user,
      host,
      failure_notify,
    }:
    let
      env = {
        MC_INSTANCES = user.home + "/.local/share/PrismLauncher/instances";
        MC_REPO = host.minecraft_repo;
        MC_REMOTE = host.minecraft_remote;
        MC_RETENTION = builtins.concatStringsSep " " (
          host.minecraft_retention or [
            "--keep-last=3"
            "--keep-daily=14"
            "--keep-weekly=8"
            "--keep-monthly=12"
          ]
        );
        MC_WARN_GIB = toString (host.minecraft_warn_gib or 10);
      };
      commands = lib.genAttrs [ "backup" "check" "restore" "sync" ] (
        name:
        pkgs.writeShellApplication {
          name = "mc-${name}";
          runtimeInputs = [
            pkgs.restic
            pkgs.rclone
            pkgs.jq
            pkgs.procps
            pkgs.coreutils
            pkgs.gnugrep
          ];
          runtimeEnv = env;
          text =
            builtins.readFile ../../modules/home-manager/minecraft-common.sh
            + builtins.readFile (../../modules/home-manager + "/minecraft-${name}.sh");
        }
      );
      setup = pkgs.writeShellApplication {
        name = "mc-setup-hooks";
        runtimeInputs = [
          pkgs.procps
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gawk
        ];
        runtimeEnv = {
          MC_PRISM_CFG = user.home + "/.local/share/PrismLauncher/prismlauncher.cfg";
        };
        text = builtins.readFile ../../modules/home-manager/minecraft-setup-hooks.sh;
      };
    in
    {
      home.packages = builtins.attrValues commands ++ [ setup ];
      systemd.user.services.mc-sync = {
        Unit = {
          Description = "Minecraft バックアップの刈り込みと Drive への同期";
          OnFailure = failure_notify.on_failure;
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${commands.sync}/bin/mc-sync";
        };
      };
      systemd.user.timers.mc-sync = {
        Unit = {
          Description = "Minecraft バックアップの刈り込みと Drive への同期";
        };
        Timer = {
          OnCalendar = "daily";
          Persistent = true;
          RandomizedDelaySec = "10m";
        };
        Install = {
          WantedBy = [ "timers.target" ];
        };
      };
    };
}
