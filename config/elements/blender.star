# 手段: Blender で 3D のモデルを作る。ROCm 版なので、ROCm で GPU の計算ができるホストでだけ使える。
# 起動中だけ GameMode で GPU と CPU の性能設定を固定するので gamemode を使う（docs/howtouse/blender.md）。
needs = ["rocm_compute"]
requires = ["gamemode"]

def user_config():
    return {"home": {"home.packages": [repoPkgWith("packages/blender-gpu-defaults", {"blender": pkg("pkgsRocm.blender")})]}}


def config():
    return {"nixos": {
        "hardware.graphics.enable": True,
        "systemd.tmpfiles.rules": [concat("L+    /opt/rocm   -    -    -     -    ", symlinkJoin("rocm-combined", [pkg("rocmPackages.rocblas"), pkg("rocmPackages.hipblas"), pkg("rocmPackages.clr")]))],
    }}
