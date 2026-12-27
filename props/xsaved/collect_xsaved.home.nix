# 目的: X のいいねとブックマークを取得し、OCR、埋め込み、タグ付けを GPU で計算して、自分用サーバ（serve_xsaved）の DB に書く
# （取得と計算の側。docs/howtouse/xsaved.md）。DB には ssh が転送した unix ソケットで接続し、DB に書く前に tweets/ を
# サーバーへ rsync する（docs/architecture/xsaved-oci.md の「書き込む順番で整合を保ち、ホストをまたぐロックを使わない」）。
serverHost: serverUser: database: cookies_from_browser: hsa_override: ml_extra: check_mount:
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  # $XDG_RUNTIME_DIR の下の、転送したソケットを置くディレクトリ。
  socketDir = "xsaved-db";
  # ssh -F の設定ファイルで使う接続名。
  server = "xsaved-server";
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue { };
  xsaved_base = import ./xsaved_base.nix { inherit inputs pkgs database cookies_from_browser hsa_override ml_extra check_mount; home = config.home.homeDirectory; };
  ssh = import ../network/ssh.nix { inherit lib; };
  failure_notify = import ../system/failure_notify.nix { };
  # xsaved は FHS 環境の中で XSAVED_PUBLISH を実行し、そこには /etc/ssh がないので、connect_ssh の Host ブロックが読まれない。
  sshConfig = pkgs.writeText "xsaved-ssh-config" ''
    Host ${server}
      HostName ${serverHost}
      User ${serverUser}
      IdentityFile ${ssh.key_path config.home.homeDirectory}
      IdentitiesOnly yes
      BatchMode yes
      StrictHostKeyChecking accept-new
      ConnectTimeout 10
      ServerAliveInterval 15
  '';
  remote = {
    XSAVED_SSH_CONFIG = sshConfig;
    XSAVED_SERVER = server;
    XSAVED_LOCAL_DATA = xsaved_base.data_dir;
    XSAVED_REMOTE_DATA = xsaved_base.data_relative;
    # サーバーのデータディレクトリからの相対パス。
    XSAVED_REMOTE_LOCK = xsaved_base.server_lock;
    XSAVED_CHECK_MOUNT = lib.boolToString xsaved_base.check_mount;
  };
  publish = pkgs.writeShellApplication {
    name = "xsaved-publish";
    runtimeInputs = [
      pkgs.openssh
      pkgs.rsync
      pkgs.util-linux
      pkgs.coreutils
      pkgs.findutils
    ];
    runtimeEnv = remote;
    text = builtins.readFile ./publish.sh;
  };
  publishExe = "${publish}/bin/xsaved-publish";
  env = pkgs.callPackage ./xsaved-env (
    xsaved_base.env_args
    // {
      inherit database;
      databaseRuntimeDir = socketDir;
      publish = publishExe;
      unpublish = "${publishExe} --remove";
    }
  );
  cli = pkgs.writeShellApplication {
    name = "xsaved";
    runtimeInputs = [
      env
      gpu-queue
      pkgs.util-linux
    ];
    runtimeEnv = {
      XSAVED_PROJECT_DIR = xsaved_base.project_dir;
      XSAVED_ML_EXTRA = xsaved_base.ml_extra;
      XSAVED_ROLE = "collect";
      XSAVED_COOKIES_FROM_BROWSER = xsaved_base.cookies_from_browser;
      XSAVED_GPU_TASKS = config.xdg.configFile."gpu-queue/config.json".source;
    };
    text = builtins.readFile ./xsaved.sh;
  };
  # タスクのコマンド。cli は宣言のファイルを参照するので、宣言には書けない。
  compute = pkgs.writeShellApplication {
    name = "xsaved-compute";
    runtimeInputs = [ env ];
    runtimeEnv = {
      XSAVED_PROJECT_DIR = xsaved_base.project_dir;
      XSAVED_ROLE = "compute";
    };
    text = builtins.readFile ./xsaved.sh;
  };
  cliExe = "${cli}/bin/xsaved";
  process = pkgs.writeShellApplication {
    name = "xsaved-process";
    runtimeInputs = [
      cli
      publish
      xsaved_base.systemd
      pkgs.openssh
      pkgs.coreutils
    ];
    runtimeEnv = remote;
    text = builtins.readFile ./process.sh;
  };
  waitDb = pkgs.writeShellScript "xsaved-wait-db" ''
    # ssh は転送先の PostgreSQL が止まっていてもソケットを作るので、ソケットの有無ではなく応答を待つ。
    for _ in $(seq 1 120); do
      ${lib.getExe' pkgs.postgresql_17 "pg_isready"} -q -h "$XDG_RUNTIME_DIR/${socketDir}" -d ${database} && exit 0
      sleep 1
    done
    echo "xsaved: ${serverHost} の PostgreSQL に 2 分つながらない（xsaved-db-tunnel.service を確かめる）" >&2
    exit 1
  '';
  # 動いている oneshot を switch で起動し直すと処理をやり直し、switch も完了を待ち続ける。
  # 転送の再起動で計算中のユニットまで止めないよう、Requires= ではなく Wants= にする。
  job =
    {
      description,
      type,
      start,
      service ? { },
    }:
    {
      Unit = {
        Description = description;
        OnFailure = failure_notify.on_failure;
        X-SwitchMethod = "keep-old";
        Wants = [ "xsaved-db-tunnel.service" ];
        After = [ "xsaved-db-tunnel.service" ];
      };
      Service = {
        Type = type;
        ExecStartPre = [
          waitDb
          "${cliExe} migrate"
        ];
        ExecStart = start;
      }
      // service;
    };
  background = {
    Nice = 19;
    IOSchedulingClass = "idle";
    # GPU の計算はサービスの外の scope で動くので、サービスを止めても残る。
    Environment = "GPU_QUEUE_CALLER=%n";
    ExecStopPost = "${lib.getExe pkgs.python3} ${../system/gpu_queue_stop_caller.py}";
    # scope が止まるまでの上限（90 秒）より長くする。
    TimeoutStopSec = 120;
  };
in
{
  home.packages = [
    env
    cli
    publish
  ];
  # requiredVramMiB は仮の値（docs/howtouse/local-llm.md の「必要な VRAM を測る」）。embed の 2 つは実測していない。
  # tag と frames は、RX 6600 で合成データを 1 回ずつ計算したときの増加量（写真 64 枚で 5826 MiB、動画の 24 フレームで
  # 5851 MiB）に余裕を足した。実際のデータでの最大値は確かめていない。
  local.gpuQueue.tasks = lib.mapAttrs (_: task: task // { command = [ (lib.getExe compute) ] ++ task.command; }) {
    xsaved-embed-text = {
      command = [
        "embed"
        "text"
      ];
      requiredVramMiB = 5200;
    };
    xsaved-embed-images = {
      command = [
        "embed"
        "images"
      ];
      requiredVramMiB = 5200;
    };
    xsaved-tag = {
      command = [ "tag" ];
      requiredVramMiB = 6000;
    };
    xsaved-frames = {
      command = [ "frames" ];
      requiredVramMiB = 6000;
    };
  };
  systemd.user.services = {
    xsaved-db-tunnel = {
      Unit = {
        Description = "xsaved の DB（${serverHost} の PostgreSQL）のソケットを ssh で転送する";
      };
      Service = {
        RuntimeDirectory = socketDir;
        ExecStart = "${lib.getExe' pkgs.openssh "ssh"} -F ${sshConfig} -N -o ExitOnForwardFailure=yes -o StreamLocalBindUnlink=yes -L %t/${socketDir}/.s.PGSQL.5432:/run/postgresql/.s.PGSQL.5432 ${server}";
        Restart = "always";
        RestartSec = 15;
      };
      Install = {
        WantedBy = [ "default.target" ];
      };
    };
    xsaved-sync = job {
      description = "X のいいねとブックマーク、返信先と引用元を取得して登録する";
      type = "oneshot";
      start = "${cliExe} sync";
    };
    xsaved-process = job {
      description = "保存したツイートの OCR と埋め込みを計算する";
      type = "oneshot";
      start = "${process}/bin/xsaved-process";
      service = background;
    };
    xsaved-frames = job {
      description = "動画のフレームを、粗い間隔から順に埋め込み、タグを付ける";
      type = "exec";
      start = "${cliExe} frames";
      service = background;
    };
  };
  # 使うときだけ起動する PC なので、起動の数分後に 1 回、その後は毎時動かす。
  systemd.user.timers = {
    xsaved-sync = {
      Unit = {
        Description = "X のいいねとブックマークを毎時取得する";
      };
      Timer = {
        OnBootSec = "5min";
        OnUnitActiveSec = "1h";
      };
      Install = {
        WantedBy = [ "timers.target" ];
      };
    };
    xsaved-process = {
      Unit = {
        Description = "OCR と埋め込みを毎時計算する";
      };
      Timer = {
        OnBootSec = "15min";
        OnUnitActiveSec = "1h";
      };
      Install = {
        WantedBy = [ "timers.target" ];
      };
    };
    xsaved-frames = {
      Unit = {
        Description = "動画の未処理フレームを計算する";
      };
      Timer = {
        OnBootSec = "20min";
        OnUnitInactiveSec = "1h";
      };
      Install = {
        WantedBy = [ "timers.target" ];
      };
    };
  };
}
