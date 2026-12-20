# The local adapter (lib/configurations.nix): how each user's plan becomes modules of the host's NixOS and
# of that user's Home Manager. The DSL and the meaning of its requirements belong to the purposes flake and
# are not tested here. The adapter's rejections are cases of tests/rejections.nix.
{
  lib,
  pkgs,
  adapter,
  fixtures,
  usersHost,
  holds,
  ...
}:
let
  plan = adapter.hostPlan "pair" "x86_64-linux";
  strings = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
  };
  host =
    (lib.evalModules {
      specialArgs = plan.args // {
        inherit pkgs;
      };
      modules = [
        plan.nixos
        {
          options = {
            assertions = lib.mkOption { type = lib.types.listOf lib.types.attrs; };
            test.values = strings;
            users.users = lib.mkOption {
              type = lib.types.attrsOf (lib.types.submodule { options.extraGroups = strings; });
            };
            home-manager.users = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options.test.words = strings;
                  options.home.stateVersion = lib.mkOption { type = lib.types.str; };
                }
              );
            };
          };
          config.home-manager.users = plan.homes;
        }
      ];
    }).config;
  inherit (host.home-manager.users) alice bob;
  count = value: lib.count (v: v == value);

  # A home of the user's own flake, which needs a NixOS setting that the host publishes.
  own = fixtures.homeConfiguration {
    system = "x86_64-linux";
    user.name = "unmanaged";
    purposes = [ "nix_ld" ];
    modules = [
      {
        home.stateVersion = "25.11";
        home.file."marker".text = "activated";
      }
    ];
  };
in
{
  adapter-wiring = holds "adapter-wiring" {
    "host and user selections share a single system module" = count "shared" host.test.values == 1;
    "only the selecting account gets the group" =
      host.users.users.alice.extraGroups == [ "audio" ] && !(host.users.users ? bob);
    "the module receives the correct user and only that home gets the requirement" =
      builtins.elem "own:alice" alice.test.words
      && builtins.elem "fact" alice.test.words
      && bob.test.words == [ ];
    "each account gets its own copy of a per-account system module" =
      count "account:alice" host.test.values == 1 && count "account:bob" host.test.values == 1;
    "host and users share one list member" = count "fact" host.test.values == 1;
  };

  # The generated activation script runs whole, with a directory in place of the running system and with
  # Nix commands that do nothing.
  standalone-home = pkgs.runCommand "standalone-home" { } ''
    mkdir bin
    for command in nix nix-build nix-env nix-store; do
      printf '#!%s\n' ${pkgs.runtimeShell} > bin/$command
      chmod +x bin/$command
    done
    sed -e "s#/run/current-system#$PWD/system#g" -e "s#^export PATH=\"#&$PWD/bin:#" \
      ${own.activationPackage}/activate > activate
    export USER=unmanaged SKIP_SANITY_CHECKS=1
    activate() {
      export HOME="$PWD/home"
      rm -rf "$HOME"
      mkdir -p "$HOME/.local/state/nix/profiles"
      bash activate > log 2>&1
    }
    refuses() {
      if activate; then echo "activated although $1" >&2; exit 1; fi
      if ! grep -q purposes: log || [ -n "$(find "$HOME" ! -type d)" ]; then
        echo "did not stop before writing although $1" >&2
        cat log >&2
        exit 1
      fi
    }

    mkdir -p system/etc/purposes system/etc/systemd/system
    refuses "the host publishes nothing"
    echo '{"version":1,"facts":[]}' > system/etc/purposes/requirements.json
    refuses "the host does not publish the setting"
    cp -f ${
      usersHost.environment.etc."purposes/requirements.json".source
    } system/etc/purposes/requirements.json
    activate || { cat log >&2; exit 1; }
    grep -q activated "$HOME/marker"
    touch system/etc/systemd/system/home-manager-unmanaged.service
    refuses "NixOS manages the same home"
    touch "$out"
  '';
}
