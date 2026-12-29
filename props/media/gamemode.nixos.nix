# 手段: ゲームや Blender の実行中のプロセス優先度、GPU 電力プロファイル、CPU コア固定と計測ツールを用意する。
# gamemode グループに入れるのは、GameMode の polkit ルールがパスワードなしで優先度を変え、
# GameMode のスクリプトが GPU の性能レベルを書けるようにするため。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.local.gamemode;
  pciSlot = baseNameOf cfg.gpu_device;
  dpmPath = "${cfg.gpu_device}/power_dpm_force_performance_level";
  # gamemoded.service の PATH には pkexec しか無いので、シェルの組み込みだけを使う。
  setLevel =
    name: level:
    toString (
      pkgs.writeShellScript "gamemode-gpu-${name}" ''
        printf '%s\n' ${lib.escapeShellArg level} > ${lib.escapeShellArg dpmPath}
      ''
    );
  allowGroup = ''RUN+="${pkgs.coreutils}/bin/chgrp gamemode ${dpmPath}", RUN+="${pkgs.coreutils}/bin/chmod 0664 ${dpmPath}"'';
in
{
  options.local.gamemode = {
    gpu_device = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.strMatching "/sys/bus/pci/devices/[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]"
      );
      default = null;
      description = "性能レベルを切り替える AMD の GPU の PCI デバイス。";
    };
    amd_performance_level = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "ゲーム実行中の AMDGPU の性能レベル（例 \"high\"）。変えないなら null。";
    };
    pin_cores = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "ゲーム実行中に固定する CPU コア（例 \"0-7,16-23\"）。固定しないなら null。";
    };
  };
  config = lib.mkMerge [
    { programs.gamemode.settings.general.renice = 10; }
    (lib.mkIf (cfg.pin_cores != null) {
      programs.gamemode.settings.cpu.pin_cores = cfg.pin_cores;
    })
    # GameMode 1.8.2 の [gpu] は、起動ごとに変わりうる cardN の番号でしか GPU を選べない。
    (lib.mkIf (cfg.gpu_device != null && cfg.amd_performance_level != null) {
      programs.gamemode.settings.custom = {
        start = setLevel "start" cfg.amd_performance_level;
        end = setLevel "end" "auto";
      };
      services.udev.extraRules = ''
        ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="${pciSlot}", DRIVER=="amdgpu", ${allowGroup}
        ACTION=="add|change", SUBSYSTEM=="drm", KERNELS=="${pciSlot}", KERNEL=="card[0-9]*", ${allowGroup}
      '';
      # switch では GPU の uevent が起きないので、動いているマシンの権限はこちらが変える。
      systemd.tmpfiles.rules = [ "z ${dpmPath} 0664 root gamemode -" ];
    })
  ];
}
