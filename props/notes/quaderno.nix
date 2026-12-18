# Quaderno を LAN で探し、見つかったら受け渡すコマンドと、systemd のユーザー timer。
# LAN に見つからないときは、ペアリング済みの Quaderno に Bluetooth の PAN をつないで探す。
# 何を受け渡すかは、寄与したコンポーネントで決まる（use_quaderno_archive は取り込み、quaderno_exchange は受け渡しフォルダ）。
{ lib, pkgs }:
{
  home =
    {
      host,
      failure_notify,
      incoming,
    }:
    let
      # 寄与は pull か exchange を渡す。同じ項目を後の寄与が渡せば、後の値を使う。
      pull = lib.foldl' (acc: w: w.value.pull or acc) null incoming;
      exchange = lib.foldl' (acc: w: w.value.exchange or acc) null incoming;
      env = {
        QUADERNO_SERIAL = host.quaderno_serial or "";
        QUADERNO_DISCOVERY_TIMEOUT = toString (host.quaderno_discovery_timeout or 15);
      }
      // lib.optionalAttrs (pull != null) {
        QUADERNO_ARCHIVE_SSH = pull.ssh;
        QUADERNO_REMOTE_ROOT = pull.remote_root;
      }
      // lib.optionalAttrs (exchange != null) {
        QUADERNO_EXCHANGE_REMOTE = exchange.remote;
        QUADERNO_SEND_DIR = exchange.send_dir;
        QUADERNO_RECEIVE_DIR = exchange.receive_dir;
        QUADERNO_RECEIVE_STATE = exchange.receive_state;
      };
      dptrp1 = pkgs.callPackage ../../packages/dpt-rp1-py { };
      scripts = pkgs.runCommand "quaderno-scripts" { } ''
        mkdir -p "$out"
        cp ${../../modules/home-manager/quaderno_plan.py} "$out/quaderno_plan.py"
        cp ${../../modules/home-manager/quaderno_archive.py} "$out/quaderno_archive.py"
        cp ${../../modules/home-manager/quaderno_transfer.py} "$out/quaderno_transfer.py"
      '';
      quaderno = pkgs.writeShellApplication {
        name = "quaderno";
        runtimeInputs = [
          (pkgs.python3.withPackages (_: [ (pkgs.python3Packages.toPythonModule dptrp1) ]))
          pkgs.openssh
          pkgs.bluez
          pkgs.networkmanager
        ];
        runtimeEnv = env;
        text = ''
          exec python3 ${scripts}/quaderno_transfer.py "$@"
        '';
      };
    in
    {
      home.packages = [
        quaderno
        dptrp1
      ];
      systemd.user.services =
        lib.optionalAttrs (pull != null) {
          quaderno-archive = {
            Unit = {
              Description = "Quaderno の文書をアーカイブへ取り込む";
              OnFailure = failure_notify.on_failure;
            };
            Service = {
              Type = "oneshot";
              ExecStart = "${quaderno}/bin/quaderno archive --background";
            };
          };
        }
        // lib.optionalAttrs (exchange != null) {
          quaderno-send = {
            Unit = {
              Description = "Send フォルダの PDF を Quaderno へ送る";
              OnFailure = failure_notify.on_failure;
              # Send が空の間は Quaderno を探さない。探索と Bluetooth の接続を毎分繰り返さずに済む。
              ConditionDirectoryNotEmpty = exchange.send_dir;
            };
            Service = {
              Type = "oneshot";
              ExecStart = "${quaderno}/bin/quaderno send --background";
            };
          };
        };
      systemd.user.timers =
        # 取り込みは、コマンドを使わない日のための保険。Quaderno が起きている間と重ならない回は何もしない。
        lib.optionalAttrs (pull != null) {
          quaderno-archive = {
            Unit = {
              Description = "Quaderno の文書を定期的に取り込む";
            };
            Timer = {
              OnActiveSec = "2min";
              OnUnitActiveSec = "${toString (host.quaderno_archive_interval or 3600)}s";
            };
            Install = {
              WantedBy = [ "timers.target" ];
            };
          };
        }
        # Quaderno は起きている短い間しか通信できない。間隔を長くすると、その間を逃して送れない。
        // lib.optionalAttrs (exchange != null) {
          quaderno-send = {
            Unit = {
              Description = "Send フォルダに PDF があれば Quaderno へ送る";
            };
            Timer = {
              OnActiveSec = "1min";
              OnUnitActiveSec = "${toString (host.quaderno_interval or 60)}s";
            };
            Install = {
              WantedBy = [ "timers.target" ];
            };
          };
        };
    };
}
