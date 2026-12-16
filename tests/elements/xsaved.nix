{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers)
    xsavedHost
    nixosHost
    systemAssertionsHold
    rejectsPurpose
    ;
  server = xsavedHost;
  serverUser = server.home-manager.users.alice;
  collector = nixosHost "test-xsaved-disk";
  collectorUser = collector.home-manager.users.alice;
  client = nixosHost "test-xsaved-client";
  package = user: name: lib.findFirst (p: (p.name or "") == name) (throw "${name} is not installed") user.home.packages;
  # 秘密を置く暗号文は人が作るので、リポジトリにない間は、どのファイルがないかを示して評価が止まる。
  backupSecrets = builtins.tryEval (
    builtins.seq (builtins.stringLength serverUser.home.activation.secrets.data) serverUser.home.activation.secrets.data
  );
in
{
  gpu-queue =
    (pkgs.runCommand "gpu-queue-tests" {
      nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ps.ruamel-yaml ])) ];
    } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME" packages
      cp -r ${../../packages/gpu-queue} packages/gpu-queue
      cp -r ${../../packages/plamo-translate} packages/plamo-translate
      python3 -B -m unittest discover -s packages/gpu-queue -v
      python3 -B -m unittest discover -s packages/plamo-translate/tests -v
      touch "$out"
    '') // { elements = [ "gpu_queue" "translate_hermes" ]; };

  xsaved-contracts =
    (lib.lazyDerivation {
      derivation = (
        assert systemAssertionsHold server;
        # サーバーは DB と検索とバックアップだけを持ち、取得と計算をしない。GPU も使わない。
        assert server.services.postgresql.ensureDatabases == [ "xsaved_alice" ];
        assert !(serverUser.systemd.user.services ? xsaved-sync);
        assert !(serverUser.systemd.user.services ? xsaved-process);
        assert !(serverUser.systemd.user.timers ? xsaved-process);
        assert !(serverUser.systemd.user.services ? gpu-queue);
        assert serverUser.systemd.user.services.xsaved-web-server.Install.WantedBy == [ "default.target" ];
        assert lib.hasInfix "--preload" (
          builtins.concatStringsSep " " serverUser.systemd.user.services.xsaved-web-server.Service.ExecStart
        );
        # 取得するホストの電源が切れても、DB のトランザクションと rsync のロックを約 90 秒で解く。
        assert server.services.openssh.settings.ClientAliveInterval == 30;
        assert server.services.openssh.settings.ClientAliveCountMax == 3;
        assert builtins.any (p: (p.pname or "") == "rsync") server.environment.systemPackages;
        assert builtins.elem "d /home/alice/.local/share/xsaved 0700 - - -" serverUser.systemd.user.tmpfiles.rules;
        assert serverUser.systemd.user.timers ? xsaved-backup;
        assert backupSecrets.success == builtins.pathExists ../../secrets/xsaved-backup.yaml;
        assert !backupSecrets.success || lib.hasInfix "/home/alice/.config/xsaved/rclone.conf" backupSecrets.value;
        # 門番は web_port へ渡し、use_xsaved を選んだホストだけを通す。
        assert lib.hasInfix "reverse_proxy 127.0.0.1:8765\n"
          server.services.caddy.virtualHosts."http://xsaved.home.arpa:8780".extraConfig;
        assert lib.hasInfix "test-xsaved-client"
          server.services.caddy.virtualHosts."http://xsaved.home.arpa:8780".extraConfig;
        # 取得と計算の側は、DB を持たず、ssh で転送したソケットにつなぐ。転送の準備ができるまで待ってから動く。
        assert !collector.services.postgresql.enable;
        assert collectorUser.systemd.user.services ? gpu-queue;
        assert collectorUser.systemd.user.timers ? xsaved-frames;
        assert collectorUser.systemd.user.services.xsaved-db-tunnel.Install.WantedBy == [ "default.target" ];
        assert lib.hasInfix "-L %t/xsaved-db/.s.PGSQL.5432:/run/postgresql/.s.PGSQL.5432 xsaved-server" (
          builtins.concatStringsSep " " collectorUser.systemd.user.services.xsaved-db-tunnel.Service.ExecStart
        );
        assert builtins.all (
          name:
          let
            unit = collectorUser.systemd.user.services."xsaved-${name}";
          in
          unit.Unit.X-SwitchMethod == "keep-old"
          && unit.Unit.Wants == [ "xsaved-db-tunnel.service" ]
          && unit.Unit.OnFailure == [ "notify-failure@%n.service" ]
          && builtins.length unit.Service.ExecStartPre == 2
        ) [ "sync" "process" "frames" ];
        assert
          collectorUser.systemd.user.timers.xsaved-sync.Timer == {
            OnBootSec = "5min";
            OnUnitActiveSec = "1h";
          };
        assert
          collectorUser.systemd.user.timers.xsaved-process.Timer == {
            OnBootSec = "15min";
            OnUnitActiveSec = "1h";
          };
        assert builtins.elem "subvol=@xsaved" collector.fileSystems."/home/alice/.local/share/xsaved".options;
        # Web UI の名前は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人まで。
        assert rejectsPurpose "test-xsaved-two-users" "x86_64-linux" "only one user per host can select serve_xsaved";
        # データベースは NixOS 側が作るので、NixOS の設定を作らないホストでは confgen が止める。
        assert rejectsPurpose "test-xsaved-standalone" "x86_64-linux" "needs nixos_system";
        # クライアントは xsaved.home.arpa を自分へ向け、手元の Caddy が自分用サーバ（nixos-oci）の門番へ渡す。
        assert builtins.elem "xsaved.home.arpa" client.networking.hosts."127.0.0.1";
        assert client.services.caddy.virtualHosts."http://xsaved.home.arpa".extraConfig == "reverse_proxy nixos-oci:8780\n";
        assert !(client.home-manager.users.test.systemd.user.services ? xsaved-sync);
        pkgs.runCommand "xsaved-contracts"
          {
            nativeBuildInputs = [
              pkgs.rsync
              pkgs.util-linux
            ];
          }
          ''
            bash ${../xsaved-scripts.sh} ${../../modules/home-manager/xsaved/publish.sh} ${../../modules/home-manager/xsaved/xsaved.sh}
            ${lib.optionalString (system == "x86_64-linux") ''
              env_run() {
                init=$(sed -n 's/.*--symlink \([^ ]*-xsaved-env-init\) \/init.*/\1/p' "$1/bin/xsaved-env")
                sed -n 's/^exec \([^ ]*-xsaved-env-run\).*/\1/p' "$init"
              }
              server_run=$(env_run ${package serverUser "xsaved-env"})
              grep -qF 'XSAVED_ML_EXTRA=ml-cpu' "$server_run"
              grep -qF "XSAVED_DATABASE_URL='host=/run/postgresql dbname=xsaved_alice'" "$server_run"
              ! grep -q 'XSAVED_PUBLISH' "$server_run"
              grep -qF 'XSAVED_ROLE=server' ${package serverUser "xsaved"}/bin/xsaved
              collector_run=$(env_run ${package collectorUser "xsaved-env"})
              grep -qF "XSAVED_DATABASE_URL=\"host=\''${XDG_RUNTIME_DIR:?}/\"'xsaved-db dbname=xsaved'" "$collector_run"
              grep -q "XSAVED_UNPUBLISH='/nix/store/[^ ]*/bin/xsaved-publish --remove'" "$collector_run"
              grep -qF 'XSAVED_ROLE=collect' ${package collectorUser "xsaved"}/bin/xsaved
              # FHS 環境の中には /etc/ssh がないので、接続先の設定を ssh -F で渡す。
              config=$(sed -n "s/^XSAVED_SSH_CONFIG='\\?\([^']*\)'\\?$/\1/p" ${package collectorUser "xsaved-publish"}/bin/xsaved-publish)
              grep -qx '  HostName nixos-oci' "$config"
              grep -qx '  User pomu' "$config"
              grep -qx '  IdentityFile /home/alice/.ssh/id_lan' "$config"
              # 受け手のロックは、サーバーのデータディレクトリからの相対パス（publish.sh が前にデータディレクトリを付ける）。
              grep -qx "XSAVED_REMOTE_LOCK='\\?write.lock'\\?" ${package collectorUser "xsaved-publish"}/bin/xsaved-publish
            ''}
            echo "xsaved contracts passed" > "$out"
          ''
      );
    })
    // {
      elements = [
        "checkout"
        "collect_xsaved"
        "gpu_queue"
        "failure_notify"
        "machine_base"
        "connect_ssh"
        "find_home_server"
        "lan_ssh_key"
        "secrets"
        "serve_xsaved"
        "use_xsaved"
        "tailnet_web"
        "tailnet_gate"
        "xsaved_backup"
        "xsaved_base"
        "xsaved_data"
        "xsaved_web_resident"
      ];
    };
}
