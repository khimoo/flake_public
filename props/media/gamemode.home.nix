# 手段: GameMode が有効な間（ゲームか Blender の起動中）、GPU の列を押さえて、ほかの GPU のタスクを待たせる。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue { };
  # GameMode はコマンドの終わりを待ち、10 秒で打ち切る。列の順番はそれより長くかかるので、サービスに待たせる。
  systemctl =
    verb:
    "${lib.getExe' pkgs.systemd "systemctl"} --user --no-block ${verb} gamemode-gpu-queue.service";
in
{
  local.gpuQueue.tasks.gamemode = {
    command = [
      (lib.getExe' pkgs.coreutils "sleep")
      "infinity"
    ];
    # LLM のモデルを載せたままでは空かず、降ろせば空く量。RX 6600 の使用量を測った値から計算すると、空きは載せたままで
    # 約 1800 MiB、降ろすと約 7300 MiB になる。ゲームが先に VRAM を使って足りないときも、列の先頭で待つので、後ろの
    # タスクは始まらない。
    requiredVramMiB = 4000;
  };
  systemd.user.services.gamemode-gpu-queue = {
    Unit = {
      Description = "GameMode が有効な間、GPU の列を押さえる";
      # GameMode が異常終了すると end が実行されず、列を押さえたままになる。
      BindsTo = [ "gamemoded.service" ];
    };
    Service = config.local.gpuQueue.callerService // {
      ExecStart = "${lib.getExe gpu-queue} run gamemode";
    };
  };
  # /etc/gamemode.ini の start と end に加わる。
  xdg.configFile."gamemode.ini".text = lib.generators.toINI { } {
    custom = {
      start = systemctl "start";
      end = systemctl "stop";
    };
  };
}
