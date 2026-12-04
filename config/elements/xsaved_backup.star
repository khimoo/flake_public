# 手段: xsaved の DB と、collect_xsaved のホストから受け取ったツイートを、restic でユーザーの表の backup_repository に毎日写し、
# 復元を確かめるコマンドを入れる。restic のパスワードと rclone の設定（秘密）も、このコンポーネントが置く。
# 秘密は secrets/secrets.yaml と別の暗号文に置き、受信者をサーバーの鍵に絞る。secrets/secrets.yaml にはほかのホストへ
# ログインする鍵があり、クラウドの VM がそれを読めるようにしないため（docs/architecture/xsaved-oci.md）。
_SECRETS_FILE = "secrets/xsaved-backup.yaml"

def _password_file(user):
    return user.home + "/.config/xsaved/restic-password"

def _rclone_config(user):
    return user.home + "/.config/xsaved/rclone.conf"

def writes(user, secrets):
    return [
        write(secrets, {"secret": "xsaved_restic_password", "path": _password_file(user), "mode": "600", "file": _SECRETS_FILE}),
        write(secrets, {"secret": "xsaved_rclone_config", "path": _rclone_config(user), "mode": "600", "file": _SECRETS_FILE}),
    ]

def user_config(user, xsaved_base, serve_xsaved, failure_notify):
    if "backup_repository" not in xsaved_base.values:
        fail("xsaved_backup: user selects xsaved_backup but has no backup_repository in [users.xsaved]")
    env = {
        "XSAVED_DATA_DIR": xsaved_base.data_dir,
        "XSAVED_PROJECT_DIR": xsaved_base.project_dir,
        "XSAVED_DATABASE": serve_xsaved.database,
        "XSAVED_CHECK_MOUNT": "true" if xsaved_base.check_mount else "false",
        "XSAVED_LOCK": xsaved_base.data_dir + "/" + xsaved_base.server_lock,
        "RESTIC_REPOSITORY": xsaved_base.values["backup_repository"],
        "RESTIC_PASSWORD_FILE": _password_file(user),
        "RCLONE_CONFIG": _rclone_config(user),
        "FLAKE_REV": flakeRev(),
    }
    backup = shellAppEnv("xsaved-backup", [pkg(p) for p in ["restic", "rclone", "util-linux", "git", "coreutils"]] + [xsaved_base.postgresql], env, repoText("modules/home-manager/xsaved/backup.sh"))
    restore = shellAppEnv("xsaved-restore-check", [pkg(p) for p in ["restic", "rclone", "coreutils", "gnused"]] + [serve_xsaved.postgresql_extensions], env, repoText("modules/home-manager/xsaved/restore-check.sh"))
    return {"home": {
        "home.packages": [restore],
        "systemd.user.services.xsaved-backup": {
            "Unit": {"Description": "取得したツイートとデータベースを restic で写す", "OnFailure": failure_notify.on_failure, "X-SwitchMethod": "keep-old"},
            "Service": {"Type": "oneshot", "ExecStart": concat(backup, "/bin/xsaved-backup"), "Nice": 10, "IOSchedulingClass": "idle"},
        },
        "systemd.user.timers.xsaved-backup": {
            "Unit": {"Description": "取得したツイートとデータベースを毎日写す"},
            "Timer": {"OnCalendar": "*-*-* 06:00:00", "Persistent": True},
            "Install": {"WantedBy": ["timers.target"]},
        },
    }}
