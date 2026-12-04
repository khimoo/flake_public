# 目的: X のいいねとブックマークを取得し、OCR、埋め込み、タグ付けを GPU で計算して、自分用サーバ（serve_xsaved）の DB に書く
# （取得と計算の側。docs/howtouse/xsaved.md）。DB には ssh が転送した unix ソケットで接続し、DB に書く前に tweets/ を
# サーバーへ rsync する（docs/architecture/xsaved-oci.md の「書き込む順番で整合を保ち、ホストをまたぐロックを使わない」）。
requires = ["find_home_server"]
needs = ["nixos_system", "rocm_compute"]

_GPU_LOCK = "/run/xsaved-gpu.lock"
# $XDG_RUNTIME_DIR の下の、転送したソケットを置くディレクトリ。
_SOCKET_DIR = "xsaved-db"
# ssh -F の設定ファイルで使う接続名。
_SERVER = "xsaved-server"

def _server(xsaved_base, machines, find_home_server):
    if "serve_xsaved" not in find_home_server.services:
        fail("collect_xsaved: no server runs serve_xsaved")
    service = find_home_server.services["serve_xsaved"]
    users = [u for u in machines.all[service["host"]]["users"] if u["name"] == service["account"]]
    values = users[0].get("xsaved", {}) if users else {}
    return service, values.get("database", xsaved_base.default_database)

def config():
    return {"nixos": {"systemd.tmpfiles.rules": ["f " + _GPU_LOCK + " 0644 root root -"]}}

def user_config(xsaved_base, machines, find_home_server, lan_ssh_key, failure_notify):
    service, database = _server(xsaved_base, machines, find_home_server)
    # xsaved は FHS 環境の中で XSAVED_PUBLISH を実行し、そこには /etc/ssh がないので、connect_ssh の Host ブロックが読まれない。
    ssh_config = file("xsaved-ssh-config", "Host " + _SERVER + "\n  HostName " + service["host"] + "\n  User " + service["account"] +
        "\n  IdentityFile " + lan_ssh_key.path + "\n  IdentitiesOnly yes\n  BatchMode yes\n  StrictHostKeyChecking accept-new\n  ConnectTimeout 10\n  ServerAliveInterval 15\n")
    remote = {
        "XSAVED_SSH_CONFIG": ssh_config,
        "XSAVED_SERVER": _SERVER,
        "XSAVED_LOCAL_DATA": xsaved_base.data_dir,
        "XSAVED_REMOTE_DATA": xsaved_base.data_relative,
        # サーバーのデータディレクトリからの相対パス。
        "XSAVED_REMOTE_LOCK": xsaved_base.server_lock,
        "XSAVED_CHECK_MOUNT": "true" if xsaved_base.check_mount else "false",
    }
    publish = shellAppEnv("xsaved-publish", [pkg(p) for p in ["openssh", "rsync", "util-linux", "coreutils", "findutils"]], remote, repoText("modules/home-manager/xsaved/publish.sh"))
    publish_exe = concat(publish, "/bin/xsaved-publish")
    args = dict(xsaved_base.env_args)
    args.update({
        "database": database,
        "databaseRuntimeDir": _SOCKET_DIR,
        "gpuLock": _GPU_LOCK,
        "publish": publish_exe,
        "unpublish": concat(publish_exe, " --remove"),
    })
    env = repoPkgWith("packages/xsaved-env", args)
    cli = shellAppEnv("xsaved", [env, pkg("util-linux")], {
        "XSAVED_PROJECT_DIR": xsaved_base.project_dir,
        "XSAVED_ML_EXTRA": xsaved_base.ml_extra,
        "XSAVED_ROLE": "collect",
        "XSAVED_COOKIES_FROM_BROWSER": xsaved_base.cookies_from_browser,
    }, repoText("modules/home-manager/xsaved/xsaved.sh"))
    cli_exe = concat(cli, "/bin/xsaved")
    process = shellAppEnv("xsaved-process", [cli, publish, xsaved_base.systemd, pkg("openssh"), pkg("coreutils")], remote, repoText("modules/home-manager/xsaved/process.sh"))
    update_env = dict(remote)
    update_env.update({"XSAVED_PROJECT_DIR": xsaved_base.project_dir, "XSAVED_REMOTE_PROJECT": xsaved_base.project_relative})
    update = shellAppEnv("xsaved-update", [pkg("git"), pkg("openssh"), pkg("util-linux"), xsaved_base.systemd, cli], update_env, repoText("modules/home-manager/xsaved/update.sh"))
    wait_db = script("xsaved-wait-db", concat(
        "# ssh は転送先の PostgreSQL が止まっていてもソケットを作るので、ソケットの有無ではなく応答を待つ。\n",
        "for _ in $(seq 1 120); do\n  ", exe("postgresql_17", "pg_isready"), " -q -h \"$XDG_RUNTIME_DIR/" + _SOCKET_DIR + "\" -d " + database + " && exit 0\n  sleep 1\ndone\n",
        "echo \"xsaved: " + service["host"] + " の PostgreSQL に 2 分つながらない（xsaved-db-tunnel.service を確かめる）\" >&2\nexit 1\n"))
    home = {
        "home.packages": [env, cli, update, publish],
        "systemd.user.services.xsaved-db-tunnel": {
            "Unit": {"Description": "xsaved の DB（" + service["host"] + " の PostgreSQL）のソケットを ssh で転送する"},
            "Service": {
                "RuntimeDirectory": _SOCKET_DIR,
                "ExecStart": concat(exe("openssh", "ssh"), " -F ", ssh_config, " -N -o ExitOnForwardFailure=yes -o StreamLocalBindUnlink=yes -L %t/" + _SOCKET_DIR + "/.s.PGSQL.5432:/run/postgresql/.s.PGSQL.5432 " + _SERVER),
                "Restart": "always",
                "RestartSec": 15,
            },
            "Install": {"WantedBy": ["default.target"]},
        },
    }
    # 動いている oneshot を switch で起動し直すと処理をやり直し、switch も完了を待ち続ける。
    # 転送の再起動で計算中のユニットまで止めないよう、Requires= ではなく Wants= にする。
    for name, description, kind, start, priority in [
        ("sync", "X のいいねとブックマーク、返信先と引用元を取得して登録する", "oneshot", concat(cli_exe, " sync"), {}),
        ("process", "保存したツイートの OCR と埋め込みを計算する", "oneshot", concat(process, "/bin/xsaved-process"), {"Nice": 19, "IOSchedulingClass": "idle"}),
        ("frames", "動画のフレームを、粗い間隔から順に埋め込み、タグを付ける", "exec", concat(cli_exe, " frames"), {"Nice": 19, "IOSchedulingClass": "idle"}),
    ]:
        unit = {
            "Description": description,
            "OnFailure": failure_notify.on_failure,
            "X-SwitchMethod": "keep-old",
            "Wants": ["xsaved-db-tunnel.service"],
            "After": ["xsaved-db-tunnel.service"],
        }
        service_values = {"Type": kind, "ExecStartPre": [wait_db, concat(cli_exe, " migrate")], "ExecStart": start}
        service_values.update(priority)
        home["systemd.user.services.xsaved-" + name] = {"Unit": unit, "Service": service_values}
    # 使うときだけ起動する PC なので、起動の数分後に 1 回、その後は毎時動かす。
    home["systemd.user.timers.xsaved-sync"] = {
        "Unit": {"Description": "X のいいねとブックマークを毎時取得する"},
        "Timer": {"OnBootSec": "5min", "OnUnitActiveSec": "1h"},
        "Install": {"WantedBy": ["timers.target"]},
    }
    home["systemd.user.timers.xsaved-process"] = {
        "Unit": {"Description": "OCR と埋め込みを毎時計算する"},
        "Timer": {"OnBootSec": "15min", "OnUnitActiveSec": "1h"},
        "Install": {"WantedBy": ["timers.target"]},
    }
    return {"home": home}
