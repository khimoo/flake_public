# 手段: 推論の要求を gpu-queue のタスクにして PolyStrata へ渡す窓口（127.0.0.1:8080）と、そのタスクの宣言。
# PolyStrata は専用のユーザーで動き、このユーザーの列を使えない。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue-next { };
  engine = "http://127.0.0.1:${toString local_llm.engine_port}";
  gate = [
    (lib.getExe pkgs.python3)
    "-B"
    "${./polystrata/gate.py}"
  ];
  models = {
    polystrata-qwen4 = local_llm.model;
    polystrata-gemma4 = local_llm.gemma_model;
  };
  script =
    name: text:
    lib.getExe (
      pkgs.writeShellApplication {
        inherit name text;
        runtimeInputs = [
          pkgs.curl
          pkgs.gnugrep
          pkgs.jq
          pkgs.systemd
        ];
      }
    );
  # curl の 7 は接続の拒否。
  telemetry = ''
    code=0
    telemetry=$(curl -s --fail --max-time 5 ${engine}/v1/telemetry) || code=$?
  '';
  guard = script "polystrata-guard" ''
    ${telemetry}
    if [ "$code" = 0 ]; then
      jq -e '.work.admission_reserved == 0' <<<"$telemetry" >/dev/null
    elif [ "$code" = 7 ]; then
      # 止まる途中のサーバも接続を拒む。エンジンのプロセスが残っていないことを確かめる。
      group=$(systemctl show -P ControlGroup polystrata.service)
      [ -z "$group" ] || grep -qx "populated 0" "/sys/fs/cgroup$group/cgroup.events" ||
        # モデルのダウンロード中。
        [ "$(systemctl show -P SubState polystrata.service)" = start-pre ]
    else
      exit 1
    fi
    exec "$@"
  '';
  vram = script "polystrata-vram" ''
    ${telemetry}
    # サーバが動いていないと、要求はすぐ失敗する。VRAM が空くまで待たせない。
    [ "$code" != 7 ] || { echo 0; exit; }
    [ "$code" = 0 ] || exit 1
    # 読み込んだモデルの計算は、PolyStrata が空けておく分（--vram-reserve-mib）に収まる。ほかのプログラムがその分を
    # 使っていると足りないので、0 にはしない。
    jq --arg model "$1" 'if .model.loaded and .model.id == $model then 128 else ${toString local_llm.load_vram_mib} end' <<<"$telemetry"
  '';
  release = script "polystrata-release" ''
    code=0
    curl -s --fail --max-time 50 -o /dev/null -H 'Content-Type: application/json' -d '{}' ${engine}/unload || code=$?
    [ "$code" = 0 ] || [ "$code" = 7 ]
  '';
in
{
  local.gpuQueue = {
    guard = [ guard ];
    # タスクには provider を書かない。書くと、もう一方のモデルを降ろせず、切り替えられない。
    providers.polystrata.release = [ release ];
    tasks = lib.mapAttrs (_: model: {
      command = gate ++ [
        "forward"
        (toString local_llm.engine_port)
      ];
      requiredVramMiB = [
        vram
        model
      ];
    }) models;
  };
  systemd.user.services.polystrata-gate = {
    Unit.Description = "PolyStrata への要求を GPU の順番に並べる窓口";
    Service = {
      ExecStart = lib.escapeShellArgs (
        gate
        ++ [
          "serve"
          (toString local_llm.port)
          (toString local_llm.engine_port)
          (lib.getExe gpu-queue)
        ]
        ++ lib.mapAttrsToList (task: model: "${model}=${task}") models
      );
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
