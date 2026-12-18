# 手段: xsaved の DB と、collect_xsaved のホストから受け取ったツイートを、restic でユーザーの表の backup_repository に毎日写し、
# 復元を確かめるコマンドを入れる。restic のパスワードと rclone の設定（秘密）も、このコンポーネントが置く。
# 秘密は secrets/secrets.yaml と別の暗号文に置き、受信者をサーバーの鍵に絞る。secrets/secrets.yaml にはほかのホストへ
# ログインする鍵があり、クラウドの VM がそれを読めるようにしないため（docs/architecture/xsaved-oci.md）。
{
  lib,
  pkgs,
  inputs,
}:
let
  _SECRETS_FILE = "secrets/xsaved-backup.yaml";
  _password_file =
    { user }:
    user.home + "/.config/xsaved/restic-password";
  _rclone_config =
    { user }:
    user.home + "/.config/xsaved/rclone.conf";
in
{
  writes =
    { user, secrets }:
    [
      {
        target = "secrets";
        value = {
          secret = "xsaved_restic_password";
          path = _password_file { user = user; };
          mode = "600";
          file = _SECRETS_FILE;
        };
      }
      {
        target = "secrets";
        value = {
          secret = "xsaved_rclone_config";
          path = _rclone_config { user = user; };
          mode = "600";
          file = _SECRETS_FILE;
        };
      }
    ];
  home =
    {
      user,
      xsaved_base,
      serve_xsaved,
      failure_notify,
    }:
    if !(xsaved_base.values ? backup_repository) then
      builtins.throw "xsaved_backup: user selects xsaved_backup but has no backup_repository in its xsaved attribute set"
    else
      let
        env = {
          XSAVED_DATA_DIR = xsaved_base.data_dir;
          XSAVED_REV = xsaved_base.project_rev;
          XSAVED_DATABASE = serve_xsaved.database;
          XSAVED_CHECK_MOUNT = lib.boolToString xsaved_base.check_mount;
          XSAVED_LOCK = (xsaved_base.data_dir + "/") + xsaved_base.server_lock;
          RESTIC_REPOSITORY = xsaved_base.values.backup_repository;
          RESTIC_PASSWORD_FILE = _password_file { user = user; };
          RCLONE_CONFIG = _rclone_config { user = user; };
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
          text = (builtins.readFile ../../modules/home-manager/xsaved/backup.sh);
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
          text = (builtins.readFile ../../modules/home-manager/xsaved/restore-check.sh);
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
      };
}
