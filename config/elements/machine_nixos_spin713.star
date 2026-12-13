kind = "machine"
requires = ["x86_64_linux", "nixos_system", "has_orientation_sensor", "personal_pc", "iio_niri", "niri_no_animations", "call_audio_virtual_sink", "remote_build"]

def config(host):
    return {"nixos_imports": [repoModule("hosts/nixos-spin713/hardware.nix")], "nixos": {
        "zramSwap.enable": True,
        "zramSwap.memoryPercent": 100,
        # ZRAM はメモリ上でランダム読み出しが速く、一方 /nix は遅い USB SD カード上にあるため、
        # 単一ページ展開（page-cluster=0）にしつつ実行ファイルのキャッシュを優先して残す（swappiness=180）。
        "boot.kernel.sysctl": {"vm.page-cluster": 0, "vm.swappiness": 180},
        "services.thermald.enable": True,
        "hardware.graphics.extraPackages": [pkg("intel-media-driver")],
        ("fileSystems", "/nix"): {"device": "/dev/disk/by-uuid/" + host.nix_uuid, "fsType": "ext4", "options": ["noatime"]},
        # 復帰直後の media change で /nix が読めなくなるのを防ぎ（docs/architecture/spin713-sd-resume.md）、
        # usb-storage 既定の HDD 扱い（rotational=1）と 2 MiB 先読みをフラッシュ向けの値に直す。
        "services.udev.extraRules": 'ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ENV{ID_FS_UUID}=="' + host.nix_uuid + '", ATTRS{idVendor}=="05e3", ATTRS{idProduct}=="0747", ATTR{../device/scsi_disk/*/manage_system_start_stop}="1", ATTR{../queue/rotational}="0", ATTR{../queue/read_ahead_kb}="128"\n',
        "boot.kernelParams": ["mem_sleep_default=s2idle"],
        "services.logind.settings.Login": {"HandleLidSwitch": "suspend-then-hibernate", "HandleLidSwitchDocked": "suspend", "HandleLidSwitchExternalPower": "ignore"},
        "systemd.sleep.settings.Sleep.HibernateDelaySec": "10m",
        "swapDevices": [{"device": host.swap_device}],
        "boot.resumeDevice": host.swap_device,
        "boot.extraModprobeConfig": "options snd-intel-dspcfg dsp_driver=4\n",
        ("environment", "etc", "libinput/local-overrides.quirks", "text"): "[Serial Keyboards]\nMatchUdevType=keyboard\nMatchName=keyd virtual keyboard\nAttrKeyboardIntegration=internal\n",
        "environment.systemPackages": [pkg("sof-firmware"), pkg("alsa-utils")],
    }}

def writes(keyd, host, ime_toggle_key):
    # 外付け向けの既定設定と競合しないよう、内蔵キーボードの ID を既定設定から除外する。
    # IME の切り替えキーは内蔵でも外付けと揃える。
    alt = dict(host.keyd_settings["alt"], **ime_toggle_key.alt_bindings)
    return [write(
        keyd,
        extra_keyboards = {
            "internal": {"ids": host.keyd_ids, "settings": dict(host.keyd_settings, alt = alt)},
        },
        exclude_default_ids = host.keyd_ids,
    )]
