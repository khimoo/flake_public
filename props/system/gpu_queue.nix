{ lib, pkgs }:
{
  needs = [
    "nixos_system"
    "rocm_compute"
  ];
  accept =
    { server }:
    server;
  public =
    { }:
    {
      cli = pkgs.writeShellApplication {
        name = "gpu-queue";
        runtimeInputs = [
          pkgs.gamemode
          pkgs.python3
        ];
        runtimeEnv = { };
        text = (
          lib.concatStrings [
            "exec python3 "
            "${../../packages/gpu-queue}"
            ''
              /gpu_queue.py "$@"
            ''
          ]
        );
      };
    };
  home =
    { gpu_queue, incoming }:
    if builtins.length incoming > 1 then
      builtins.throw "gpu_queue: only one translation server can be configured"
    else
      {
        home.packages = [ gpu_queue.cli ];
        systemd.user.services.gpu-queue = {
          Unit = {
            Description = "GPU の計算を受け付け順に実行する";
          };
          Service = {
            ExecStart = lib.concatStrings (
              [
                gpu_queue.cli
                "/bin/gpu-queue daemon"
              ]
              ++ map (w: " ${w.value}") incoming
            );
            Restart = "on-failure";
            KillMode = "control-group";
            TimeoutStopSec = 5;
            UMask = "0077";
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };
}
