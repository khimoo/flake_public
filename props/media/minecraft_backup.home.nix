{
  lib,
  pkgs,
  config,
  host,
  ...
}:
let
  failure_notify = import ../system/failure_notify.nix { };
  backup_storage = import ../system/backup_storage.nix { inherit lib host; };
  env = {
    MC_INSTANCES = config.home.homeDirectory + "/.local/share/PrismLauncher/instances";
    MC_REPO = backup_storage.path host.minecraft_repo;
    MC_STORAGE_DIR = backup_storage.root;
    MC_STORAGE_DEVICE = host.data_device;
    MC_STORAGE_SUBVOLUME = backup_storage.subvolume;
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
        pkgs.util-linux
      ];
      runtimeEnv = env;
      text = builtins.readFile ./minecraft-common.sh + builtins.readFile (./. + "/minecraft-${name}.sh");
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
      MC_PRISM_CFG = config.home.homeDirectory + "/.local/share/PrismLauncher/prismlauncher.cfg";
    };
    text = builtins.readFile ./minecraft-setup-hooks.sh;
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
}
