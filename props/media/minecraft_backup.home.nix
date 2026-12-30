backup_dir: data_device: minecraft_repo: minecraft_remote:
{
  lib,
  pkgs,
  config,
  ...
}:
let
  failure_notify = import ../system/failure_notify.nix { };
  backup_storage = import ../system/backup_storage.nix { inherit lib backup_dir; };
  env = {
    MC_INSTANCES = config.home.homeDirectory + "/.local/share/PrismLauncher/instances";
    MC_REPO = backup_storage.path minecraft_repo;
    MC_STORAGE_DIR = backup_storage.root;
    MC_STORAGE_DEVICE = data_device;
    MC_STORAGE_SUBVOLUME = backup_storage.subvolume;
    MC_REMOTE = minecraft_remote;
    MC_RETENTION = builtins.concatStringsSep " " [
      "--keep-last=3"
      "--keep-daily=14"
      "--keep-weekly=8"
      "--keep-monthly=12"
    ];
    MC_WARN_GIB = "10";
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
in
{
  home.packages = builtins.attrValues commands;
  # 値は Qt の INI の書式で書く。$INST_ID は Prism Launcher が展開する。
  programs.prismlauncher.settings = {
    PreLaunchCommand = ''mc-check \"$INST_ID\"'';
    PostExitCommand = ''mc-backup \"$INST_ID\"'';
  };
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
