# 手段: cargo とその子プロセスを、デスクトップより優先度の低い build.slice で動かす（docs/howtouse/cargo-build-slice.md）。
{ lib, pkgs }:
{
  needs = [ "linux" ];
  writes =
    { rust }:
    let
      wrapper = pkgs.writeShellScript "cargo-build-slice" (
        lib.concatStrings [
          "cargo_build_slice_busctl=\""
          (lib.getExe' pkgs.systemd "busctl")
          ''
            "
          ''
          "cargo_build_slice_readlink=\""
          (lib.getExe' pkgs.coreutils "readlink")
          ''
            "
          ''
          "cargo_build_slice_sleep=\""
          (lib.getExe' pkgs.coreutils "sleep")
          ''
            "
          ''
          (builtins.readFile ../../modules/home-manager/dev/cargo-build-slice.sh)
        ]
      );
    in
    [
      {
        target = "rust";
        kwargs = {
          rustc_launcher = wrapper;
        };
      }
    ];
}
