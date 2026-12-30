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
  configurations = import ./configurations.nix { inherit inputs owner; };
  # The toplevel of a fixture pulls in its whole configuration, so a feature's throw surfaces here.
  system =
    configurations: host:
    (configurations.mkFixtureSystem host).config.system.build.toplevel.drvPath;
  cases = {
    # Features stop a configuration that would overwrite files, write into another user's home or
    # configure a service that cannot work, instead of generating it.
    duplicate-clone-destination = {
      value = system configurations "test-duplicate-clone";
      message = "private_repos: duplicate clone destination";
    };
    clone-outside-home = {
      value = system configurations "test-outside-clone";
      message = "personal_files: destinations must live below";
    };
    duplicate-secret-destination = {
      value = system configurations "test-duplicate-secret";
      message = "personal_files: duplicate secret destination";
    };
    secret-outside-home = {
      value = system configurations "test-outside-secret";
      message = "personal_files: destinations must live below";
    };
    duplicate-ssh-key-name = {
      value = system configurations "test-ssh-duplicate";
      message = "personal_files: duplicate SSH key filename";
    };
    ssh-key-name-collision = {
      value = system configurations "test-ssh-collision";
      message = "secrets: duplicate SSH key filename";
    };
    remote-build-to-itself = {
      value = system configurations "test-remote-build-self";
      message = "remote_build: this host is the home server";
    };
    gpu-task-declared-twice = {
      value = system configurations "test-gpu-task-twice";
      message = "is defined multiple times while it's expected to be unique";
    };
    # Each user has a queue of their own, and two queues would start tasks on the same GPU at once.
    gpu-queue-of-two-users = {
      value = system configurations "test-gpu-queue-two-users";
      message = "conflicting requirements for test-gpu-queue-two-users.local.gpuQueue.owner";
    };
    two-xsaved-servers-on-a-host = {
      value = system configurations "test-xsaved-two-users";
      message = "conflicting requirements for test-xsaved-two-users.local.xsaved.owner";
    };
    gui-app-without-gpu = {
      value = system configurations "test-gui-app-without-gpu";
      message = ".gpu' was accessed but has no value defined";
    };
    work-wsl-rejects-owner-git-identity = {
      value = system configurations "test-work-owner-identity";
      message = "nixos-work-wsl: test must not commit as the repository owner";
    };
    work-wsl-rejects-personal-secrets = {
      value = system configurations "test-work-personal-secrets";
      message = "nixos-work-wsl: test must not decrypt the owner's secrets";
    };
    work-wsl-rejects-home-rewriter = {
      value = system configurations "test-work-home-rewriter";
      message = "nixos-work-wsl: the agents of nixos must not use the models at home";
    };
    agent-config-outside-home = {
      value =
        system
          (import ./configurations.nix {
            inherit inputs;
            owner = owner // {
              agent_config_root = "../another-user/config";
            };
          })
          "test-agents";
      message = "agent_links: mutable checkouts must belong";
    };
  };
in
if case == null then builtins.mapAttrs (_: c: c.message) cases else cases.${case}.value