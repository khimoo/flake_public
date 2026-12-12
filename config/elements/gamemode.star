# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
needs = ["nixos_system"]

def public():
    return {"packages": [
        pkg("gamemode"),
        pkg("mangohud"),
        pkg("numactl"),
    ]}

def config(host):
    gm = getattr(host, "gamemode", {})
    settings = {"general": {"renice": 10}}
    gpu = {}
    if "gpu_device" in gm:
        gpu["gpu_device"] = gm["gpu_device"]
    if "amd_performance_level" in gm:
        gpu["amd_performance_level"] = gm["amd_performance_level"]
    if gpu:
        gpu["apply_gpu_optimisations"] = "accept-responsibility"
        settings["gpu"] = gpu
    if "pin_cores" in gm:
        settings["cpu"] = {"pin_cores": gm["pin_cores"]}
    return {"nixos": {
        "programs.gamemode.enable": True,
        "programs.gamemode.settings": settings,
        "environment.systemPackages": [
            pkg("mangohud"),
            pkg("numactl"),
        ],
    }}

def user_config(user):
    # GameMode の polkit ルールがパスワードなしで GPU クロックや優先度を変えられるようにする。
    return {"nixos": {("users", "users", user.name, "extraGroups"): ["gamemode"]}}
