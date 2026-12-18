# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
{ lib, pkgs }:
{
  needs = [ "nixos_system" ];
  public =
    { }:
    {
      packages = [
        pkgs.gamemode
        pkgs.mangohud
        pkgs.numactl
      ];
    };
  nixos =
    { host }:
    let
      gm = host.gamemode or { };
      gpu = lib.filterAttrs (
        name: _:
        lib.elem name [
          "gpu_device"
          "amd_performance_level"
        ]
      ) gm;
    in
    {
      programs.gamemode.settings = {
        general = {
          renice = 10;
        };
      }
      // lib.optionalAttrs (gpu != { }) {
        gpu = gpu // {
          apply_gpu_optimisations = "accept-responsibility";
        };
      }
      // lib.optionalAttrs (gm ? pin_cores) {
        cpu = {
          inherit (gm) pin_cores;
        };
      };
    };
  user_nixos =
    { user }:
    # GameMode の polkit ルールがパスワードなしで GPU クロックや優先度を変えられるようにする。
    {
      users.users.${user.name}.extraGroups = [ "gamemode" ];
    };
}
