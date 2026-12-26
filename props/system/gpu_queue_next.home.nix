# 手段: 宣言した GPU のタスクを、VRAM の空きを確かめて一つずつ実行する（projects/gpu-queue-next/README.md）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.local.gpuQueue;
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue-next { };
  argv = types.nonEmptyListOf types.str;
  # 二つのモジュールの宣言を混ぜると、どちらも書いていないコマンドができる。
  records =
    options:
    mkOption {
      type = types.attrsOf (types.uniq (types.submodule { inherit options; }));
      default = { };
    };
in
{
  options.local.gpuQueue = {
    device = mkOption {
      type = types.uniq types.externalPath;
      description = "GPU の sysfs のディレクトリ。";
      example = "/sys/bus/pci/devices/0000:03:00.0";
    };
    tasks = records {
      command = mkOption {
        type = argv;
        description = "タスクのコマンド。呼び出しの引数は後ろに付く。";
      };
      requiredVramMiB = mkOption {
        type = types.either types.ints.unsigned argv;
        description = "始めるときに空いている必要がある VRAM。または、それを出力するコマンド。";
      };
      provider = mkOption {
        type = types.nullOr (types.enum (lib.attrNames cfg.providers));
        default = null;
        description = "タスクが使う常駐サーバ。このタスクのためには release を実行しない。";
      };
    };
    providers = records {
      release = mkOption {
        type = argv;
        description = "常駐サーバに VRAM を空けさせるコマンド。";
      };
    };
  };
  config = {
    home.packages = [ gpu-queue ];
    xdg.configFile."gpu-queue/config.json".source = pkgs.runCommand "gpu-queue-config.json" { } ''
      cp ${pkgs.writeText "gpu-queue-declarations.json" (builtins.toJSON cfg)} "$out"
      ${lib.getExe gpu-queue} --config "$out" check
    '';
  };
}
