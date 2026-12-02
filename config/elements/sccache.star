requires = ["build_slice"]

def _sccache_script(body):
    return concat(
        'sccache_exe="', exe("sccache", "sccache"), '"\n',
        """
set_sccache_socket() {
    local namespace
    namespace=$(""", exe("coreutils", "readlink"), """ /proc/self/ns/mnt 2>/dev/null) || return 1
    [[ $namespace =~ ^mnt:\\[([0-9]+)\\]$ ]] || return 1
    sccache_socket=${XDG_RUNTIME_DIR:-/run/user/$UID}/sccache/${BASH_REMATCH[1]}.sock
}
""", body,
    )

def writes(rust):
    tools = {
        "coreutils": ["cp", "mkdir", "mktemp", "mv", "rm", "sha256sum", "touch"],
        "findutils": ["find"],
        "gnutar": ["tar"],
    }
    tool_paths = [
        concat("out_dir_", name, '="', exe(package, name), '"\n')
        for package, names in tools.items()
        for name in names
    ]
    body = concat(*(tool_paths + [repoText("modules/home-manager/dev/cargo-sccache.sh")]))
    launcher = script("cargo-sccache", _sccache_script(body))
    return [write(rust, rustc_launcher = launcher, last = True)]

def user_config():
    daemon = script("sccache-server", _sccache_script("""
set_sccache_socket || exit 1
export SCCACHE_SERVER_UDS=$sccache_socket
export SCCACHE_START_SERVER=1 SCCACHE_NO_DAEMON=1 SCCACHE_IDLE_TIMEOUT=0
exec "$sccache_exe"
"""))
    client = scriptBin("sccache", _sccache_script("""
if set_sccache_socket && [[ -S $sccache_socket ]]; then
    export SCCACHE_SERVER_UDS=$sccache_socket
fi
exec "$sccache_exe" "$@"
"""))
    return {"home": {
        "home.packages": [client],
        "systemd.user.services.sccache": {
            "Unit": {"Description": "sccache compiler cache"},
            "Service": {
                "ExecStart": daemon,
                "Slice": "build.slice",
                "OOMPolicy": "continue",
                "Restart": "on-failure",
                "RuntimeDirectory": "sccache",
                "RuntimeDirectoryMode": "0700",
            },
            "Install": {"WantedBy": ["default.target"]},
        },
    }}
