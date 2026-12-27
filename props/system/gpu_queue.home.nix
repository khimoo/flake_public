# 手段: 宣言した GPU のタスクを、VRAM の空きを確かめて一つずつ実行する（projects/gpu-queue/README.md）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.local.gpuQueue;
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue { };
  argv = types.nonEmptyListOf types.str;
  requirement =
    task:
    if cfg.guard == [ ] then
      task.requiredVramMiB
    else
      cfg.guard
      ++ (
        if builtins.isInt task.requiredVramMiB then
          [
            (lib.getExe' pkgs.coreutils "echo")
            (toString task.requiredVramMiB)
          ]
        else
          task.requiredVramMiB
      );
  declarations =
    tasks:
    pkgs.writeText "gpu-queue-declarations.json" (
      builtins.toJSON {
        inherit (cfg) device providers;
        inherit tasks;
      }
    );
  guarded = lib.mapAttrs (_: task: task // { requiredVramMiB = requirement task; }) cfg.tasks;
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
    guard = mkOption {
      type = types.uniq (types.listOf types.str);
      default = [ ];
      description = ''
        どのタスクを始める前にも実行するコマンド。後ろに付くコマンド（必要な VRAM を出力する）を、GPU の計算が列の外に
        残っていないときだけ exec する。失敗している間は、どのタスクも始まらない。
      '';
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
    configFile = mkOption {
      type = types.package;
      readOnly = true;
      description = "宣言をまとめたファイル。世代の切り替えを越えて動く呼び出し元が、起動したときのタスクを使い続けるために渡す。";
    };
    callerService = mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
      description = "gpu-queue を呼ぶ systemd のサービスの Service に足す設定。サービスを止めると、始めたタスクも止まる。";
    };
  };
  config = {
    home.packages = [ gpu-queue ];
    xdg.configFile."gpu-queue/config.json".source = cfg.configFile;
    local.gpuQueue.callerService = {
      # タスクはサービスの外の scope で動くので、サービスを止めても残る。
      Environment = "GPU_QUEUE_CALLER=%n";
      ExecStopPost = "${lib.getExe pkgs.python3} ${./gpu_queue_stop_caller.py}";
      # scope が止まるまでの上限（90 秒）より長くする。
      TimeoutStopSec = 120;
    };
    local.gpuQueue.configFile = pkgs.runCommand "gpu-queue-config.json" { } ''
      # guard を付けると、必要な VRAM を出力するコマンドは guard の引数になり、検査されない。
      ${lib.getExe gpu-queue} --config ${declarations cfg.tasks} check
      cp ${declarations guarded} "$out"
      ${lib.getExe gpu-queue} --config "$out" check
    '';
  };
}
