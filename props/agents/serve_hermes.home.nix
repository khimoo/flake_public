# 目的: Hermes の Gateway をユーザーサービスとして常駐させ、アプリが接続しなくても会話・cron・Webapp が動くようにする
# （docs/architecture/hermes-architecture.md）。設定・認証情報・記憶は ~/.hermes に置き、Nix から書き換えない。
{
  config,
  pkgs,
  ...
}:
let
  failure_notify = import ../system/failure_notify.nix { };
  backup_dir = "${config.xdg.stateHome}/hermes-backup";
  backup = pkgs.writeShellApplication {
    name = "hermes-daily-maintenance";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.hermes-agent
    ];
    runtimeEnv.HERMES_HOME = "${config.home.homeDirectory}/.hermes";
    text = ''
      mkdir -p ${backup_dir}
      # 同梱のスキルは store の権限のまま読み取り専用で入り、Hermes が自分で直せない。
      chmod -R u+w "$HERMES_HOME/skills"
      # Nix の store から写したファイルは 1970 年の日付を持つ。hermes backup はそれを zip に入れられず、
      # 1 つでもあると失敗として扱い、古い控えも消さない。
      find "$HERMES_HOME" -type f ! -newermt 1980-01-02 -exec touch {} +
      hermes backup -o ${backup_dir} -k 7
    '';
  };
in
{
  # Hermes Desktop は ssh で接続するとき、更新中かの確認とプロセスの管理を接続先の python3 で行う。
  # 無いと「Could not prove that the remote Hermes install is clear for SSH startup.」を出し、接続を繰り返す。
  home.packages = [ pkgs.python3 ];

  # 上流の Nix モジュール（services.hermes-agent）は使わない。HERMES_MANAGED と ~/.hermes/.managed を必ず置き、
  # `hermes model` と Webapp のモデル選択を止めるため。固定したい設定は /etc/hermes/config.yaml（serve_hermes.nixos.nix）に置く。
  # 単位名を hermes-gateway にしないのは、Hermes が起動のたびに同名の単位を自分の雛形で書き直そうとし、
  # store へのリンクを壊すため。終了コードの扱いは Hermes の雛形（hermes_cli/gateway_systemd_unit_text.py）に合わせる。
  systemd.user.services.hermes-agent = {
    Unit = {
      Description = "Hermes Agent Gateway";
      OnFailure = failure_notify.on_failure;
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = "${pkgs.hermes-agent}/bin/hermes gateway run --external-supervisor";
      # 印がないと、Hermes は systemd の停止を異常な終了とみなして 1 で終わり、更新のたびに失敗として通知される。
      ExecStop = "-${pkgs.hermes-agent.hermesVenv}/bin/python -m gateway.systemd_stop_mark";
      WorkingDirectory = config.home.homeDirectory;
      Environment = [
        "HERMES_HOME=${config.home.homeDirectory}/.hermes"
        # 端末ツールに、このユーザーが使えるコマンドと cron の systemd-run を見せる。
        "PATH=${pkgs.hermes-agent}/bin:/run/wrappers/bin:/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin"
      ];
      Restart = "always";
      RestartSec = 5;
      RestartForceExitStatus = 75;
      SuccessExitStatus = 75;
      RestartPreventExitStatus = 78;
      KillMode = "mixed";
      TimeoutStopSec = 180;
      UMask = "0077";
    };
    Install.WantedBy = [ "default.target" ];
  };

  # 同じディスクに置くので、誤操作と壊れたデータからは戻せるが、ホストを失うと一緒に失う。
  systemd.user.services.hermes-backup = {
    Unit = {
      Description = "Hermes の会話・記憶・スキル・設定の控えを取る";
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${backup}/bin/hermes-daily-maintenance";
      # 控えには認証情報も入る。
      UMask = "0077";
      Nice = 10;
      IOSchedulingClass = "idle";
    };
  };
  systemd.user.timers.hermes-backup = {
    Unit.Description = "Hermes の控えを毎日取る";
    Timer = {
      OnCalendar = "*-*-* 05:00:00";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
