# Configurations that must stop evaluating, each with a part of the message it stops with. A throw is
# visible only as the error of an evaluation, so scripts/check.sh evaluates every case on its own,
# outside the build sandbox:
#   nix eval --impure --json --expr 'import ./tests/rejections.nix { }'                  the cases
#   nix eval --impure --raw --expr 'import ./tests/rejections.nix { case = "<name>"; }'  one case
{
  case ? null,
}:
let
  inherit ((builtins.getFlake (toString ../.))) inputs;
  owner = import ./owner.nix;
  inherit (import ./configurations.nix { inherit inputs; }) fixtures adapter;
  system =
    configurations: host:
    (configurations.mkSystem {
      hostname = host;
      modules = [ ./fixtures/new-host.nix ];
    }).config.system.build.toplevel.drvPath;
  assertions =
    configurations: host:
    builtins.deepSeq
      (configurations.mkSystem {
        hostname = host;
        modules = [ ./fixtures/new-host.nix ];
      }).config.assertions
      "";
  standaloneSystemSelect =
    /.
    + builtins.unsafeDiscardStringContext (
      builtins.toFile "standalone-system.dsl" ''
        select {
          shared(local)
        }
      ''
    );
  cases = {
    # The adapter stops a plan it cannot place.
    home-rule-for-a-user-without-home-manager = {
      value = assertions adapter "unmanaged";
      message = "user carol: home_manager = false, but selected rules configure a home";
    };
    two-users-in-a-standalone-home = {
      value = (adapter.mkHome { name = "pair"; }).activationPackage.drvPath;
      message = "host pair: a standalone home has exactly one user";
    };
    nixos-requirement-in-a-standalone-home = {
      value =
        (adapter.homeConfiguration {
          system = "x86_64-linux";
          user.name = "carol";
          props = [ ./adapter/props ];
          from = standaloneSystemSelect;
          modules = [ { home.stateVersion = "25.11"; } ];
        }).activationPackage.drvPath;
      message = "has requirements outside home-manager.users.carol";
    };
    # Features stop a configuration that would overwrite files, write into another user's home or
    # configure a service that cannot work, instead of generating it.
    duplicate-clone-destination = {
      value = system fixtures "test-duplicate-clone";
      message = "private_repos: duplicate clone destination";
    };
    clone-outside-home = {
      value = system fixtures "test-outside-clone";
      message = "personal_files: destinations must live below";
    };
    duplicate-secret-destination = {
      value = system fixtures "test-duplicate-secret";
      message = "personal_files: duplicate secret destination";
    };
    secret-outside-home = {
      value = system fixtures "test-outside-secret";
      message = "personal_files: destinations must live below";
    };
    duplicate-ssh-key-name = {
      value = system fixtures "test-ssh-duplicate";
      message = "personal_files: duplicate SSH key filename";
    };
    ssh-key-name-collision = {
      value = system fixtures "test-ssh-collision";
      message = "secrets: duplicate SSH key filename";
    };
    quaderno-archive-in-another-home = {
      value = system fixtures "test-quaderno-other-home";
      message = "quaderno: archive points to another user's home";
    };
    remote-build-to-itself = {
      value = system fixtures "test-remote-build-self";
      message = "remote_build: this host is the home server";
    };
    two-xsaved-servers-on-a-host = {
      value = system fixtures "test-xsaved-two-users";
      message = "conflicting requirements for local.xsaved.owner";
    };
    agent-config-outside-home = {
      value =
        system
          (import ./configurations.nix {
            inherit inputs;
            owner = owner // {
              agent_config_root = "../another-user/config";
            };
          }).fixtures
          "test-agents";
      message = "agent_links: mutable checkouts must belong";
    };
  };
in
if case == null then builtins.mapAttrs (_: c: c.message) cases else cases.${case}.value
