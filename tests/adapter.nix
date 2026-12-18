# The local adapter (lib/purpose-config.nix, plan-host.nix, element-modules.nix, tools/purpose-plan): how
# it turns the plan of a host into NixOS and Home Manager modules, and which definitions it stops. The DSL
# itself and the meaning of its requirements belong to the purposes flake and are not tested here.
{
  lib,
  pkgs,
  inputs,
  owner,
  holds,
  rejects,
  ...
}:
let
  hostFilesIn =
    root:
    lib.mapAttrs (name: _: root + "/hosts/${name}.nix") (
      lib.mapAttrs' (file: type: lib.nameValuePair (lib.removeSuffix ".nix" file) type) (
        builtins.readDir ./purpose-config/hosts
      )
    );
  wiring = import ../lib/purpose-config.nix {
    inherit pkgs owner;
    root = ./purpose-config;
    hostFiles = hostFilesIn ./purpose-config;
    purposeSrc = inputs.purposes;
  };
  options =
    { lib, ... }:
    {
      options.assertions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
      };
      options.test =
        lib.genAttrs [ "values" "provider" "tags" "words" ] (
          _:
          lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          }
        )
        // {
          home = lib.mkOption { type = lib.types.str; };
        };
    };
  evaluate =
    module: overrides:
    (lib.evalModules {
      specialArgs = {
        inherit pkgs;
        # contract.nix imports this module for alpha and beta.
        inputs.contract.nixosModules.shared = _: { test.provider = [ "provider" ]; };
      };
      modules = [
        options
        module
        overrides
      ];
    }).config;
  nixos = host: overrides: evaluate (wiring.modules host).nixos overrides;
  home = host: user: evaluate (wiring.modules host).homes.${user} { };
  meets = config: builtins.all (a: a.assertion) config.assertions;
  sorted = lib.sort lib.lessThan;
  both = (nixos "both" { }).test;

  # The fixture copied and changed by script, so one rejection breaks one rule of it.
  rejectsChange =
    name: script: message:
    let
      root = "${pkgs.runCommand "adapter-fixture" { } ''
        cp -r ${./purpose-config} "$out"
        chmod -R u+w "$out"
        cd "$out"
        ${script}
      ''}";
    in
    rejects {
      inherit name root message;
      hostFiles = hostFilesIn root;
      host = "both";
    };
  purposesOfBoth = purposes: ''
    cat > hosts/both.nix <<'EOF'
    { framework }:
    framework.host {
      props = [ ../props ];
      system = "x86_64-linux";
      users = [ { name = "test"; purposes = ${purposes}; } ];
    }
    EOF
  '';
in
{
  adapter-wiring = holds "adapter-wiring" {
    "a rule runs the file it names beside its own DSL file" =
      (wiring.configOf "both").sources == {
        alpha = "props/alpha/component.nix";
        beta = "props/beta/component.nix";
        contract = "props/contract.nix";
        decoy = "props/renamed/renamed.nix";
        renamed = "props/renamed/implementation.nix";
      }
      &&
        sorted both.values == [
          "alpha"
          "beta"
        ]
      && (nixos "renamed" { }).test.values == [ "implementation" ];
    "a rule that no purpose reaches adds no settings" =
      (nixos "one" { }).test.values == [ "beta" ] && (nixos "one" { }).test.tags == [ "beta" ];
    "a module that two components reach through one component enters once" =
      both.provider == [ "provider" ];
    "a component that two users select enters the NixOS configuration once" =
      (nixos "twice" { }).test.values == [ "alpha" ];
    "each user's home gets the home requirements of that user's purposes" =
      (home "twice" "test").test.words == [ "hello" ] && (home "twice" "other").test.words == [ "bye" ];
    "a home function reads the values of its user" = (home "twice" "other").test.home == "/home/other";
    "each ground call of a rule with parameters adds its requirements" =
      sorted (nixos "paired" { }).test.tags == [
        "alpha"
        "pair"
      ];
    "the requirements of a rule with a file become assertions on the final values" =
      meets (nixos "both" { }) && !meets (nixos "both" { test.tags = lib.mkForce [ "beta" ]; });
  };

  adapter-rejections = pkgs.runCommand "adapter-rejections" {
    rejections = [
      (rejectsChange "absent-file" ''echo 'absent <= { unsafe("absent.nix") }' >> props/shared.dsl''
        ''props/shared.dsl:7:1: absent names unsafe("absent.nix"), but props/absent.nix does not exist''
      )
      # The file throws when imported, so the message shows that the adapter did not read it.
      (rejectsChange "unnamed-file" ''
        sed -i 's/unsafe("component.nix"), //' props/alpha/alpha.dsl
        echo 'throw "component.nix was imported"' > props/alpha/component.nix
      '' "props/alpha/component.nix: no rule names it")
      (rejectsChange "file-beside-another-rule" "rm props/beta/component.nix"
        ''beta names unsafe("component.nix"), but props/beta/component.nix does not exist''
      )
      (rejectsChange "file-of-two-rules"
        ''echo 'alias <= { unsafe("component.nix") }' >> props/alpha/alpha.dsl''
        "props/alpha/component.nix: alias and alpha all name it with unsafe"
      )
      (rejectsChange "rule-with-two-files" ''
        echo '{ }' > props/second.nix
        sed -i 's/^contract <= .*/contract <= { unsafe("contract.nix"), unsafe("second.nix") }/' props/shared.dsl
      '' "contract: names props/contract.nix, props/second.nix with unsafe")
      (rejectsChange "file-of-a-rule-with-parameters"
        ''printf 'filed(x) <= { unsafe("contract.nix") }\nuses <= { filed(1) }\n' >> props/shared.dsl''
        "filed(1): unsafe names the Nix file of a component, which is a rule without parameters"
      )
      (rejectsChange "purposes-not-a-list" (purposesOfBoth ''"alpha"'')
        "purposes must be a list of component names"
      )
      (rejectsChange "unknown-purpose" (purposesOfBoth ''[ "absent" ]'') ''unknown component "absent"'')
      (rejectsChange "missing-machine-fact" ''
        echo '{ kind = "machine_fact"; }' > props/fact.nix
        echo '{ needs = [ "fact" ]; nixos = { }: { test.values = [ "needy" ]; }; }' > props/needy.nix
        printf 'fact <= { unsafe("fact.nix") }\nneedy <= { unsafe("needy.nix") }\n' >> props/shared.dsl
        ${purposesOfBoth ''[ "needy" ]''}
      '' "needy is true for user test on host both")
      (rejectsChange "reference-outside-the-rule" ''
        echo '{ nixos = { beta }: { test.values = [ "reader" ]; }; }' > props/reader.nix
        echo 'reader <= { unsafe("reader.nix") }' >> props/shared.dsl
      '' "reads or writes beta, which the rule for reader")
    ];
    # The DSL files of props form one namespace, so a name defined twice stops the planner, which
    # names both definitions.
    plannerOutput = pkgs.runCommand "adapter-rejections-duplicate-name" { } ''
      cp -r ${./purpose-config} fixture
      chmod -R u+w fixture
      cd fixture
      echo 'alpha <= { tagged("again") }' >> props/shared.dsl
      if ${wiring.planner}/bin/purpose-plan $(find props -name '*.dsl' | sort | sed 's/.*/--source & &/') > /dev/null 2> log; then
        exit 1
      fi
      grep -F props/shared.dsl:7:1 log && grep -F props/alpha/alpha.dsl:1:1 log || { cat log; exit 1; }
      touch "$out"
    '';
  } ''touch "$out"'';
}
