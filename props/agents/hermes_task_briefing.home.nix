workspace:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  ssh = import ../network/ssh.nix { inherit lib; };
  failure_notify = import ../system/failure_notify.nix { };
  hermes_home = "${config.home.homeDirectory}/.hermes";
  hermes_task = pkgs.writeShellApplication {
    name = "hermes-task";
    runtimeInputs = [
      pkgs.hermes-agent
      pkgs.openssh
      pkgs.python3
    ];
    runtimeEnv = {
      HERMES_HOME = hermes_home;
      HERMES_BIN = lib.getExe pkgs.hermes-agent;
      PYTHONPATH = "${pkgs.linkFarm "hermes-memex-format" { "hermes_memex_format.py" = ./hermes_memex_format.py; }}";
      TRIAGE_STATE_DIR = "${config.xdg.stateHome}/hermes-task-triage";
      WORKSTATION_HOST = ssh.tailnet workspace;
    };
    text = ''
      exec python3 "${./hermes-task.py}" "$@"
    '';
  };
  service = part: {
    Unit = {
      Description = "${part}のタスクを 1 件、Hermes push へ差し出す";
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe hermes_task} next --context mobile --offer --push";
      UMask = "0077";
    };
  };
  timer = part: calendar: {
    Unit.Description = "${part}にタスクを 1 件差し出す";
    Timer = {
      OnCalendar = calendar;
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
in
{
  home.packages = [ hermes_task ];

  home.activation.hermesTaskSkill = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    skills_dir=${lib.escapeShellArg "${hermes_home}/skills"}
    if [ ! -L "$skills_dir" ]; then
      run install -Dm0644 ${./hermes-task-skill.md} "$skills_dir/task-pacemaker/SKILL.md"
    elif [ -d "$skills_dir" ]; then
      run mkdir -p "$skills_dir/task-pacemaker"
      run ln -sfn ${./hermes-task-skill.md} "$skills_dir/task-pacemaker/SKILL.md"
    fi
  '';

  systemd.user.services = {
    hermes-task-pacemaker-morning = service "朝";
    hermes-task-pacemaker-evening = service "夕方";
  };
  systemd.user.timers = {
    hermes-task-pacemaker-morning = timer "朝" "*-*-* 08:30:00";
    hermes-task-pacemaker-evening = timer "夕方" "*-*-* 18:30:00";
  };
}
