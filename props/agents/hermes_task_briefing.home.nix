# 手段: 常駐する Hermes のホストで収集済みタスク候補（pinboard / memex / mail）を名寄せし、
# 朝・夕・週次でスマホの Hermes アプリへ 1 画面ブリーフィングを送る。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  hermes = import ./hermes.nix { inherit lib; };
  failure_notify = import ../system/failure_notify.nix { };
  decide = pkgs.writeShellApplication {
    name = "gemini-decide";
    runtimeInputs = [ pkgs.python3 ];
    runtimeEnv = {
      GEMINI_DECISIONS_DEFAULT_KEY_FILE = "${config.xdg.configHome}/${hermes.google_api_key}";
    };
    text = ''
      exec python3 "${./gemini-decide.py}" "$@"
    '';
  };
  briefing = pkgs.writeShellApplication {
    name = "hermes-task-briefing";
    runtimeInputs = [
      pkgs.hermes-agent
      pkgs.python3
    ];
    runtimeEnv = {
      HERMES_HOME = "${config.home.homeDirectory}/.hermes";
      HERMES_BIN = "${lib.getExe pkgs.hermes-agent}";
      TRIAGE_STATE_DIR = "${config.xdg.stateHome}/hermes-task-triage";
    };
    text = ''
      exec python3 "${./hermes-task-briefing.py}" "$@"
    '';
  };
  mkService = mode: desc: {
    Unit = {
      Description = desc;
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe briefing} --mode ${mode}";
      UMask = "0077";
    };
  };
  mkTimer = calendar: desc: {
    Unit.Description = desc;
    Timer = {
      OnCalendar = calendar;
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
in
{
  home.packages = [
    briefing
    decide
  ];

  systemd.user.services = {
    hermes-task-briefing-morning = mkService "morning" "朝のタスクブリーフィングを Hermes push へ送る";
    hermes-task-briefing-evening = mkService "evening" "夕方の当日締切・緊急タスク確認を Hermes push へ送る";
    hermes-task-briefing-weekly = mkService "weekly" "週次のタスク棚卸しを Hermes push へ送る";
  };

  systemd.user.timers = {
    hermes-task-briefing-morning = mkTimer "*-*-* 08:00:00" "毎朝 8 時にタスクブリーフィングを送る";
    hermes-task-briefing-evening = mkTimer "*-*-* 18:00:00" "毎夕 18 時に緊急タスクを確認する";
    hermes-task-briefing-weekly = mkTimer "Sun *-*-* 20:00:00" "毎週日曜 20 時に週次棚卸しを送る";
  };
}