# 手段: Blender で 3D のモデルを作る。ROCm 版なので、ROCm で GPU の計算ができるホストでだけ使える。
# 起動中だけ GameMode で GPU と CPU の性能設定を固定するので gamemode を使う（docs/howtouse/blender.md）。
{ lib, pkgs }:
{
  needs = [ "rocm_compute" ];
  home =
    { }:
    {
      home.packages = [
        (pkgs.callPackage ../../packages/blender-gpu-defaults {
          blender = pkgs.pkgsRocm.blender;
        })
      ];
    };
  nixos =
    { }:
    {
      systemd.tmpfiles.rules = [
        (lib.concatStrings [
          "L+    /opt/rocm   -    -    -     -    "
          (pkgs.symlinkJoin {
            name = "rocm-combined";
            paths = [
              pkgs.rocmPackages.rocblas
              pkgs.rocmPackages.hipblas
              pkgs.rocmPackages.clr
            ];
          })
        ])
      ];
    };
}
