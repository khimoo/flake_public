{ pkgs, ... }:
let
  llama = pkgs.callPackage ./llama-cpp-vulkan { };
  plamoServer =
    size: port: args:
    pkgs.writeShellScript "plamo-server-${size}" (
      "exec ${llama}/bin/llama-server -m \"$HOME/.local/share/plamo/plamo-3-translate-${size}-Q4_K_M.gguf\" -c 8192 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port ${toString port} --alias plamo-3-translate --jinja --no-prefill-assistant ${args}\n"
    );
in
{
  # 設定 repo の claude/settings.json が PATH から呼ぶ。
  home.packages = [ (pkgs.callPackage ../../projects/plamo-translate { }) ];
  local.gpu_queue = {
    server = plamoServer "8b" 18080 "";
  };
  # GPU を借りられないときに、翻訳のフックが使う。
  systemd.user.services.plamo-cpu = {
    Unit = {
      Description = "PLaMo 3 Translate 2B を CPU で動かす";
    };
    Service = {
      ExecStart = plamoServer "2b" 18081 "--device none --sleep-idle-seconds 300";
      Nice = 10;
      Restart = "on-failure";
      RestartSec = 30;
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
