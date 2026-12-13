# `ng-remote`: 自分用サーバの作業場所（serve_workspace）を sshfs でマウントし、手元の ng で開く。
# fusermount3 は programs.fuse.enable が /run/wrappers/bin に置く setuid wrapper を使うため deps に入れない。
requires = ["find_home_server", "sshfs_editing"]

def user_config(ng, find_home_server):
    if "serve_workspace" not in find_home_server.services:
        fail("ng_remote: no server runs serve_workspace")
    return {"home": {"home.packages": [shellAppEnv(
        "ng-remote",
        [ng.package, pkg("sshfs"), pkg("openssh"), pkg("util-linux"), pkg("coreutils")],
        {
            "NG_REMOTE_HOST": find_home_server.services["serve_workspace"]["tailnet"],
            "NG_REMOTE_LUA": file("ng-remote.lua", repoText("modules/home-manager/dev/ng-remote/ng-remote.lua")),
        },
        repoText("modules/home-manager/dev/ng-remote/ng-remote.sh"),
    )]}}
