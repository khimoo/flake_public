# 部品: PLaMo 3 Translate の llama-server。8B は GPU Queue のタスクとして翻訳のたびに動き、2B は CPU で常に動く。
{ lib, pkgs, ... }:
let
  plamo = import ./plamo.nix { inherit pkgs; };
  llama = pkgs.callPackage ./llama-cpp-vulkan { };
  plamoServer =
    size: port: args:
    pkgs.writeShellScript "plamo-server-${size}" (
      "exec ${llama}/bin/llama-server -m \"$HOME/.local/share/plamo/plamo-3-translate-${size}-Q4_K_M.gguf\" -c 8192 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port ${toString port} --alias plamo-3-translate --jinja --no-prefill-assistant ${args}\n"
    );
in
{
  local.gpuQueue.tasks.${plamo.gpu_task} = {
    command = [
      (lib.getExe (pkgs.callPackage ./plamo_8b.nix { server = plamoServer "8b" plamo.gpu_port ""; }))
    ];
    # 仮の値（docs/howtouse/local-llm.md の「必要な VRAM を測る」）。RX 6600 で 2 回訳したときは、どちらも 5055 MiB 増えた。
    # 長い文での最大値は分かっていない。
    requiredVramMiB = 6200;
  };
  # GPU をすぐに使えないときに使う。
  systemd.user.services.plamo-cpu = {
    Unit = {
      Description = "PLaMo 3 Translate 2B を CPU で動かす";
    };
    Service = {
      ExecStart = plamoServer "2b" plamo.cpu_port "--device none --sleep-idle-seconds 300";
      Nice = 10;
      Restart = "on-failure";
      RestartSec = 30;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
