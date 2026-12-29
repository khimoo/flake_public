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
  local_router = (import ./hermes.nix { inherit lib; }).settings.providers.local-router;
  hermes_home = "${config.home.homeDirectory}/.hermes";

  # タスクを差し出す順。上の項目で差が付かないときだけ、下の項目で比べる。
  order = [
    "deadline" # 期限が近い順。期限の無いものは後
    "scheduled" # 予定日（⏳）が来たもの
    "paperwork" # 事務（LifeState/Admin/、#生活、メール、郵便物の写真）
    "oldest" # 先に入った順
  ];
  # 期限までこの日数以内なら、PC の要るタスクもスマホへ送り、返事があるまで朝夕に送り直す。
  remind_days = 3;
  # 次にすることを書くモデル。前のモデルが止まっているか、使える答えを返さないときだけ、次のモデルに頼む。
  models = [
    {
      provider = "local-router";
      model = local_router.default_model;
      health_url = "${local_router.api}/models";
    }
    {
      provider = "claude-cli";
      model = "opus";
    }
  ];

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
      TASK_ORDER = toString order;
      TASK_REMIND_DAYS = toString remind_days;
      TASK_MODELS_FILE = (pkgs.formats.json { }).generate "hermes-task-models.json" models;
    };
    # order の名前の誤りを、サーバの上ではなく build で止める。
    derivationArgs.postCheck = ''
      "$target" --help > /dev/null
    '';
    text = ''
      exec python3 "${./hermes-task.py}" "$@"
    '';
  };
  service = description: command: {
    Unit = {
      Description = description;
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe hermes_task} ${command}";
      UMask = "0077";
    };
  };
  push = part: service "${part}のタスクを 1 件、Hermes push に送る" "next --context mobile --offer --push";
  timer = description: calendar: {
    Unit.Description = description;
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
    hermes-task-pacemaker-morning = push "朝";
    hermes-task-pacemaker-evening = push "夕方";
    hermes-task-prep = service "次に出すタスクを下ごしらえする" "prep";
  };
  systemd.user.timers = {
    hermes-task-pacemaker-morning = timer "朝にタスクを 1 件送る" "*-*-* 08:30:00";
    hermes-task-pacemaker-evening = timer "夕方にタスクを 1 件送る" "*-*-* 18:30:00";
    # PC が毎時 0 分に揃えた後に動かす。
    hermes-task-prep = timer "1 時間ごとに、次に出すタスクを下ごしらえする" "*-*-* *:10:00";
  };
}
