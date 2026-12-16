needs = ["nixos_system", "rocm_compute"]

def accept(server):
    return server

def public():
    return {"cli": shellAppEnv("gpu-queue", [pkg("gamemode"), pkg("python3")], {},
        concat("exec python3 ", repoPath("packages/gpu-queue"), '/gpu_queue.py "$@"\n'))}

def user_config(gpu_queue, incoming):
    if len(incoming) > 1:
        fail("gpu_queue: only one translation server can be configured")
    return {"home": {
        "home.packages": [gpu_queue.cli],
        "systemd.user.services.gpu-queue": {
            "Unit": {"Description": "GPU の計算を受け付け順に実行する"},
            "Service": {
                "ExecStart": concat(gpu_queue.cli, "/bin/gpu-queue daemon", *[concat(" ", w.value) for w in incoming]),
                "Restart": "on-failure",
                "KillMode": "control-group",
                "TimeoutStopSec": 5,
                "UMask": "0077",
            },
            "Install": {"WantedBy": ["default.target"]},
        },
    }}
