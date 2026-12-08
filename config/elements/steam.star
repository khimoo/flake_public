# 手段: Steam でゲームをする。
needs = ["nixos_system"]
requires = ["pipewire"]

def config(gamemode):
    return {"nixos": {
        "programs.steam.enable": True,
        # Steam の FHS サンドボックス内から起動オプションで呼ぶツール群。
        # gamescope は programs.gamescope.capSysNice が /run/wrappers/bin に置くため、ここには含めない。
        "programs.steam.extraPackages": gamemode.packages,
        "programs.gamescope.enable": True,
        "programs.gamescope.capSysNice": True,
        "programs.gamescope.enableWsi": True,
        # Proton の NT 同期プリミティブをカーネル側で処理し、CPU オーバーヘッドを減らす。
        # extraRules は 99-local.rules に入り 73-seat-late.rules の uaccess より後に評価されるため、MODE="0666" で許可する。
        "boot.kernelModules": ["ntsync"],
        "services.udev.extraRules": 'KERNEL=="ntsync", MODE="0666"\n',
        "hardware.graphics.enable32Bit": True,
        # Steam の 32bit のゲームの音のため。pipewire のコンポーネントに置くと、ゲームをしないホストにも 32bit 版の PipeWire が入る。
        "services.pipewire.alsa.support32Bit": True,
    }}
