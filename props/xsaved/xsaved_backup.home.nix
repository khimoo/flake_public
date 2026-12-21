# 手段: xsaved の DB と、collect_xsaved のホストから受け取ったツイートを、restic でユーザーの表の backup_repository に毎日写し、
# 復元を確かめるコマンドを入れる。restic のパスワードと rclone の設定（秘密）も、このコンポーネントが置く。
# 秘密は secrets/secrets.yaml と別の暗号文に置き、受信者をサーバーの鍵に絞る。secrets/secrets.yaml にはほかのホストへ
# ログインする鍵があり、クラウドの VM がそれを読めるようにしないため（docs/architecture/xsaved-oci.md）。
database: web_port: ml_extra: backup_repository:
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  _SECRETS_FILE = "secrets/xsaved-backup.yaml";
  _password_file = "${config.home.homeDirectory}/.config/xsaved/restic-password";
  _rclone_config = "${config.home.homeDirectory}/.config/xsaved/rclone.conf";
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs database web_port ml_extra backup_repository; home = config.home.homeDirectory; };
  serve_xsaved = import ./serve_xsaved.nix { inherit inputs pkgs database web_port ml_extra; home = config.home.homeDirectory; };
  failure_notify = import ../system/failure_notify.nix { };
  # user は config から決まる引数なので、モジュールの形を user で変えず、値の側で確かめる。
  repository =
    if backup_repository == null then
      throw "xsaved_backup: user selects xsaved_backup but has no backup_repository fact"
    else
      backup_repository;
  env = {
    XSAVED_DATA_DIR = xsaved_base.data_dir;
    XSAVED_REV = xsaved_base.project_rev;
    XSAVED_DATABASE = serve_xsaved.database;
    XSAVED_CHECK_MOUNT = lib.boolToString xsaved_base.check_mount;
    XSAVED_LOCK = (xsaved_base.data_dir + "/") + xsaved_base.server_lock;
    RESTIC_REPOSITORY = repository;
    RESTIC_PASSWORD_FILE = _password_file;
    RCLONE_CONFIG = _rclone_config;
    FLAKE_REV = inputs.self.rev or inputs.self.dirtyRev or "unknown";
  };
  backup = pkgs.writeShellApplication {
    name = "xsaved-backup";
    runtimeInputs = (
      map (p: (lib.getAttrFromPath (lib.splitString "." p) pkgs)) [
        "restic"
        "rclone"
        "util-linux"
        "coreutils"
      ]
      ++ [ xsaved_base.postgresql ]
    );
    runtimeEnv = env;
    text = (builtins.readFile ./backup.sh);
  };
  restore = pkgs.writeShellApplication {
    name = "xsaved-restore-check";
    runtimeInputs = (
      map (p': (lib.getAttrFromPath (lib.splitString "." p') pkgs)) [
        "restic"
        "rclone"
        "coreutils"
        "gnused"
      ]
      ++ [ serve_xsaved.postgresql_extensions ]
    );
    runtimeEnv = env;
    text = (builtins.readFile ./restore-check.sh);
  };
in
{
  home.packages = [ restore ];
  systemd.user.services.xsaved-backup = {
    Unit = {
      Description = "取得したツイートとデータベースを restic で写す";
      OnFailure = failure_notify.on_failure;
      X-SwitchMethod = "keep-old";
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${backup}/bin/xsaved-backup";
      Nice = 10;
      IOSchedulingClass = "idle";
    };
  };
  systemd.user.timers.xsaved-backup = {
    Unit = {
      Description = "取得したツイートとデータベースを毎日写す";
    };
    Timer = {
      OnCalendar = "*-*-* 06:00:00";
      Persistent = true;
    };
    Install = {
      WantedBy = [ "timers.target" ];
    };
  };
  local.secrets.xsaved_backup = [
    {
      secret = "xsaved_restic_password";
      path = _password_file;
      mode = "600";
      file = _SECRETS_FILE;
    }
    {
      secret = "xsaved_rclone_config";
      path = _rclone_config;
      mode = "600";
      file = _SECRETS_FILE;
    }
  ];
}
