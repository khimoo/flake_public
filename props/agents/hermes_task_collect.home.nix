server:
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  pinboard = inputs.qml-media-pinboard.packages.${pkgs.stdenv.hostPlatform.system}.default;
  ssh = import ../network/ssh.nix { inherit lib; };
  failure_notify = import ../system/failure_notify.nix { };
  collector = pkgs.writeShellApplication {
    name = "hermes-task-collect";
    runtimeInputs = [
      pkgs.openssh
      pkgs.python3
    ];
    runtimeEnv = {
      BOARD_JSON = "${config.xdg.stateHome}/qml-media-pinboard/board.json";
      MEMEX_DIR = "${config.home.homeDirectory}/sagyo/memex";
      STATE_DIR = "${config.xdg.stateHome}/hermes-task-collector";
      THUNDERBIRD_DIR = "${config.home.homeDirectory}/.thunderbird";
      GEMINI_DECIDE_BIN = "/etc/profiles/per-user/${config.home.username}/bin/gemini-decide";
      PINBOARD_BIN = lib.getExe' pinboard "qml-media-pinboard";
      PYTHONPATH = "${pkgs.linkFarm "hermes-memex-format" { "hermes_memex_format.py" = ./hermes_memex_format.py; }}";
      REMOTE_HOST = ssh.tailnet server;
    };
    text = ''
      exec python3 "${./hermes-task-collect.py}" "$@"
    '';
  };
in
{
  home.packages = [ collector ];

  systemd.user.services.hermes-task-collect = {
    Unit = {
      Description = "media-pinboard と memex と Thunderbird のメールを Hermes のタスクの待ち行列と揃える";
      OnFailure = failure_notify.on_failure;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe collector}";
      UMask = "0077";
      Nice = 10;
    };
  };

  systemd.user.timers.hermes-task-collect = {
    Unit.Description = "1 時間ごとに media-pinboard と memex と Thunderbird のメールを Hermes のタスクの待ち行列と揃える";
    Timer = {
      OnCalendar = "hourly";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}