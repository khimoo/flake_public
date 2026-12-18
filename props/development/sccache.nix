{ lib, pkgs }:
let
  # sccache の本体と、マウント名前空間ごとのソケット（cargo の各サンドボックスで別のサーバを使う）。
  sccacheScript =
    body:
    ''
      sccache_exe="${lib.getExe' pkgs.sccache "sccache"}"

      set_sccache_socket() {
          local namespace
          namespace=$(${lib.getExe' pkgs.coreutils "readlink"} /proc/self/ns/mnt 2>/dev/null) || return 1
          [[ $namespace =~ ^mnt:\[([0-9]+)\]$ ]] || return 1
          sccache_socket=''${XDG_RUNTIME_DIR:-/run/user/$UID}/sccache/''${BASH_REMATCH[1]}.sock
      }
    ''
    + body;
in
{
  writes =
    { rust }:
    let
      tools = {
        coreutils = [
          "cp"
          "mkdir"
          "mktemp"
          "mv"
          "rm"
          "sha256sum"
          "touch"
        ];
        findutils = [ "find" ];
        gnutar = [ "tar" ];
      };
      toolPaths = lib.concatStrings (
        lib.concatLists (
          lib.mapAttrsToList (
            package:
            map (name: ''
              out_dir_${name}="${lib.getExe' pkgs.${package} name}"
            '')
          ) tools
        )
      );
      launcher = pkgs.writeShellScript "cargo-sccache" (
        sccacheScript (toolPaths + builtins.readFile ../../modules/home-manager/dev/cargo-sccache.sh)
      );
    in
    [
      {
        target = "rust";
        kwargs = {
          rustc_launcher = launcher;
          last = true;
        };
      }
    ];
  home =
    { }:
    let
      daemon = pkgs.writeShellScript "sccache-server" (sccacheScript ''

        set_sccache_socket || exit 1
        export SCCACHE_SERVER_UDS=$sccache_socket
        export SCCACHE_START_SERVER=1 SCCACHE_NO_DAEMON=1 SCCACHE_IDLE_TIMEOUT=0
        exec "$sccache_exe"
      '');
      client = pkgs.writeShellScriptBin "sccache" (sccacheScript ''

        if set_sccache_socket && [[ -S $sccache_socket ]]; then
            export SCCACHE_SERVER_UDS=$sccache_socket
        fi
        exec "$sccache_exe" "$@"
      '');
    in
    {
      home.packages = [ client ];
      systemd.user.services.sccache = {
        Unit = {
          Description = "sccache compiler cache";
        };
        Service = {
          ExecStart = daemon;
          Slice = "build.slice";
          OOMPolicy = "continue";
          Restart = "on-failure";
          RuntimeDirectory = "sccache";
          RuntimeDirectoryMode = "0700";
        };
        Install = {
          WantedBy = [ "default.target" ];
        };
      };
    };
}
