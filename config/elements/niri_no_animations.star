# 手段: Niri のアニメーションを切る。描画と CPU の負荷を減らす。
needs = ["nixos_system"]

def writes(niri_config):
    return [write(niri_config, animations = ["off"])]
