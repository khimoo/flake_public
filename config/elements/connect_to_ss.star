# 手段: ss の会社 PC に接続する。デスクトップの Windows VM の中で MotionPro（VPN）を動かし、RDP で会社 PC に入る。
needs = ["nixos_system"]
requires = ["windows_vm", "network_manager"]

def config():
    dispatcher = shellApp(
        "work-vpn-tethering-route",
        [pkg("iproute2"), pkg("glibc.bin"), pkg("gawk"), pkg("coreutils")],
        repoText("modules/nixos/work-vpn-tethering-route.sh"),
    )
    return {"nixos": {
        "networking.networkmanager.dispatcherScripts": [{
            "source": concat(dispatcher, "/bin/work-vpn-tethering-route"),
            "type": "basic",
        }],
    }}
