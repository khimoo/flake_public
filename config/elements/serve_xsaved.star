# 目的: 自分用サーバとして xsaved の DB と検索を公開する。PostgreSQL を動かし、tailnet の門番の後ろに検索の Web UI を置く
# （サーバの側。docs/howtouse/xsaved.md）。取得と計算は collect_xsaved を選んだホストが ssh 越しに行い、
# このホストの xsaved は DB を読むサブコマンドだけを実行する。
def _quote(value):
    return "'" + value.replace("'", "'\"'\"'") + "'"

def _database(value):
    if not value or len(value) > 63 or value[0] not in "abcdefghijklmnopqrstuvwxyz_" or any([c not in "abcdefghijklmnopqrstuvwxyz_0123456789" for c in value.elems()]):
        fail("xsaved: invalid database identifier")
    return value

requires = ["tailnet_gate"]
needs = ["nixos_system"]
role = True

_DEFAULT_PORT = 8765

def public(xsaved_base):
    values = xsaved_base.values
    port = values.get("web_port", _DEFAULT_PORT)
    if type(port) != "int" or port < 1 or port > 65535:
        fail("xsaved: invalid web port")
    database = _database(values.get("database", xsaved_base.default_database))
    args = dict(xsaved_base.env_args)
    args["database"] = database
    env = repoPkgWith("packages/xsaved-env", args)
    cli = shellAppEnv("xsaved", [env, pkg("util-linux")], {
        "XSAVED_PROJECT_DIR": xsaved_base.project_dir,
        "XSAVED_ML_EXTRA": xsaved_base.ml_extra,
        "XSAVED_ROLE": "server",
    }, repoText("modules/home-manager/xsaved/xsaved.sh"))
    return {
        "database": database,
        "web_port": port,
        "env": env,
        "cli": cli,
        "postgresql_extensions": pkgWithPackages("postgresql_17", ["pgvector", "pgroonga"]),
    }

def config(host, roles):
    # Web UI の名前（xsaved.home.arpa）は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人までにする。
    users = [name for name, chosen in roles.hosts.get(host.hostname, {}).items() if "serve_xsaved" in chosen]
    if len(users) > 1:
        fail("xsaved: only one user per host can select serve_xsaved (" + ", ".join(sorted(users)) + ")")
    return {"nixos": {
        "services.postgresql.enable": True,
        "services.postgresql.package": pkg("postgresql_17"),
        "services.postgresql.extensions": pkgSetFn(["pgvector", "pgroonga"]),
        # collect_xsaved のホストは、ssh の非対話のコマンドで rsync を受け、git push で checkout を送る。
        "environment.systemPackages": [pkg("rsync"), pkg("git")],
        # 取得の途中で collect_xsaved のホストの電源が切れても、約 90 秒で接続を閉じ、DB のトランザクションと rsync のロックを解く。
        "services.openssh.settings.ClientAliveInterval": 30,
        "services.openssh.settings.ClientAliveCountMax": 3,
    }}

def user_config(user, xsaved_base, serve_xsaved, tailnet_web):
    database = serve_xsaved.database
    owner = user.name.replace('"', '""')
    nixos = {
        "services.postgresql.ensureDatabases": [database],
        "services.postgresql.ensureUsers": [{"name": user.name}],
        # 所有者では拡張を作れないので、DB とロールの作成後に superuser で流す。
        "systemd.services.postgresql-setup.script": mkAfter(
            "psql -tAc " + _quote('ALTER DATABASE "' + database + '" OWNER TO "' + owner + '"') + "\n" +
            "psql -d " + _quote(database) + " -tAc 'CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pgroonga'\n"),
    }
    # tailnet の端末からは、門番（tailnet_gate）を通して http://xsaved.home.arpa/ で開く。門番は use_xsaved を選んだホストだけを通す。
    name = tailnet_web.names["serve_xsaved"]
    nixos[("services", "caddy", "virtualHosts", "http://" + name + ":" + str(tailnet_web.gate_port))] = {
        "extraConfig": tailnet_web.gate["serve_xsaved"] + "reverse_proxy 127.0.0.1:" + str(serve_xsaved.web_port) + "\n",
    }
    return {
        "home": {
            "home.packages": [serve_xsaved.env, serve_xsaved.cli],
            # collect_xsaved のホストは、ここにあるロックを取ってから rsync する。最初の送信の前にも要る。
            "systemd.user.tmpfiles.rules": ["d " + xsaved_base.data_dir + " 0700 - - -"],
        },
        "home_imports": [repoModule("modules/home-manager/xsaved/nixos-only.nix")],
        "nixos": nixos,
    }
