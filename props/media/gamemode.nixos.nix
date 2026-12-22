# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
# gamemode グループに入れるのは、GameMode の polkit ルールがパスワードなしで GPU クロックや優先度を変えられるようにするため。
{ config, lib, ... }:
let
  cfg = config.local.gamemode;
  gpu = lib.filterAttrs (_: value: value != null) {
    inherit (cfg) gpu_device amd_performance_level;
  };
in
{
  options.local.gamemode = {
    gpu_device = lib.mkOption {
      type = lib.types.nullOr lib.types.int;
      default = null;
      description = "GameMode の GPU 最適化に使う GPU の番号（device）。最適化しないなら null。";
    };
    amd_performance_level = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "AMDGPU の電力プロファイル（例 \"high\"）。使わないなら null。";
    };
    pin_cores = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "ゲーム実行中に固定する CPU コア（例 \"0-7,16-23\"）。固定しないなら null。";
    };
  };
  config.programs.gamemode.settings = {
    general = {
      renice = 10;
    };
  }
  // lib.optionalAttrs (gpu != { }) {
    gpu = gpu // {
      apply_gpu_optimisations = "accept-responsibility";
    };
  }
  // lib.optionalAttrs (cfg.pin_cores != null) {
    cpu = {
      pin_cores = cfg.pin_cores;
    };
  };
}
