{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers) home nixosHost hasLauncher;
in
{
  ng_remote-contracts =
    (lib.lazyDerivation {
      derivation = (
        assert !(hasLauncher home.config "ng-remote");
        assert !(hasLauncher (nixosHost "nixos-desktop").home-manager.users.pomu "ng-remote");
        assert hasLauncher (nixosHost "nixos-spin713").home-manager.users.pomu "ng-remote";
        pkgs.runCommand "ng_remote-contracts" { } ''
          echo "ng_remote contracts passed" > "$out"
        ''
      );
    })
    // {
      elements = [
        "ng_remote"
        "gui_edit_on_home_server"
      ];
      hosts = [
        "nixos-desktop"
        "nixos-spin713"
      ];
    };

  ng-remote =
    (lib.lazyDerivation {
      derivation = (
        pkgs.runCommand "ng-remote"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.neovim-unwrapped
              pkgs.gawk
            ];
          }
          ''
            export HOME="$TMPDIR"
            python3 ${../ng-remote.py} \
              ${../../modules/home-manager/dev/ng-remote/ng-remote.sh} \
              ${../../modules/home-manager/dev/ng-remote/ng-remote.lua}
            touch "$out"
          ''
      );
    })
    // {
      elements = [ "ng_remote" ];
    };
}
