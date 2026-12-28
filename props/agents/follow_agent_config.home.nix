# 手段: 持ち主の GitHub の鍵を置かないホストで、設定 repo の clone を GitHub の main に追従させる。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  agent_links = import ./agent_links.nix {
    inherit lib;
    root = config.local.owner.agent_config_root;
    home = config.home.homeDirectory;
  };
  failure_notify = import ../system/failure_notify.nix { };
in
{
  systemd.user.services.follow-agent-config = {
    Unit = {
      Description = "エージェント設定 repo を GitHub に追従させる";
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      Environment = [ "PATH=${lib.makeBinPath [ pkgs.openssh ]}" ];
      # Hermes はリンク越しにこの clone へスキルを書く。消さないよう、早送りできないときは失敗させる。
      ExecStart = "${lib.getExe pkgs.git} -C ${agent_links.root} pull --ff-only";
    };
  };
  systemd.user.timers.follow-agent-config = {
    Unit.Description = "エージェント設定 repo を 15 分ごとに GitHub に追従させる";
    Timer = {
      OnCalendar = "*:0/15";
      RandomizedDelaySec = 60;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
