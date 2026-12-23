# 目的: Hermes の Gateway をユーザーサービスとして常駐させ、アプリが接続しなくても会話・cron・Webapp が動くようにする
# （docs/architecture/hermes-architecture.md）。設定・認証情報・記憶は ~/.hermes に置き、Nix から書き換えない。
{
  config,
  pkgs,
  ...
}:
let
  failure_notify = import ../system/failure_notify.nix { };
in
{
  # 上流の Nix モジュール（services.hermes-agent）は使わない。HERMES_MANAGED と ~/.hermes/.managed を必ず置き、
  # `hermes model` と Webapp のモデル選択を止めるため。固定したい設定は /etc/hermes/config.yaml（hermes_gateway.nixos.nix）に置く。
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
}
