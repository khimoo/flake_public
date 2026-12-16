needs = ["x86_64_linux", "rocm_compute"]

def user_config(host, user, gpu_queue):
    data = user.home + "/.local/share/mimikopi"
    env = repoPkgWith("packages/mimikopi-env", {
        "dataDir": data,
        "hsaOverrideGfxVersion": getattr(host, "mimikopi_hsa_override", None),
    })
    cli = shellAppEnv("mimikopi-env", [gpu_queue.cli], {}, concat('exec gpu-queue run ', env, '/bin/mimikopi-env "$@"\n'))
    return {
        "home": {"home.packages": [cli]},
        # 手で subvol を作る前でも起動できるよう nofail にする。書き込み前の mount 確認は mimikopi が行う。
        "nixos": {("fileSystems", data): {"device": host.data_device, "fsType": "btrfs", "options": ["subvol=" + host.mimikopi_data_subvolume, "noatime", "compress=zstd", "nofail"]}},
    }
