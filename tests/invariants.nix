# Requirements that hold whatever purposes the users choose. A requirement about a feature holds on every
# real host and user that selects the feature, so the checks read the real configurations and stay true
# when a purpose is added or removed. Owner isolation needs users that differ in what they select, so it
# reads the fixture host tests/hosts/test-agents-users.nix.
{
  lib,
  pkgs,
  owner,
  fixtures,
  holds,
  rejects,
  real,
  ...
}:
let
  hosts = lib.mapAttrs (_: h: h.config) real;
  users = lib.concatLists (
    lib.mapAttrsToList (
      hostName: host:
      lib.mapAttrsToList (userName: user: {
        label = "${hostName}/${userName}";
        inherit host user;
      }) host.home-manager.users
    ) hosts
  );
  # One requirement per real user (or host), named so that a failure says where it broke.
  forEachUser =
    requirement: f:
    lib.listToAttrs (map (u: lib.nameValuePair "${u.label}: ${requirement}" (f u)) users);
  forEachHost =
    requirement: f:
    lib.mapAttrs' (name: host: lib.nameValuePair "${name}: ${requirement}" (f host)) hosts;

  hasPackage = user: name: builtins.any (p: (p.name or "") == name) user.home.packages;
  secretsOf = user: user.home.activation.secrets.data or "";
  mentions = needle: text: lib.hasInfix needle text;

  fixture =
    (fixtures.mkSystem {
      hostname = "test-agents-users";
      modules = [ ../examples/new-host.nix ];
    }).config.home-manager.users;
  inherit (fixture) alice bob;
  wsl = hosts.nixos-work-wsl;
  wslUser = wsl.home-manager.users.nixos;
  ociUser = hosts.nixos-oci.home-manager.users.pomu;

  # The bodies of the window rules of a generated Niri config.
  windowRules =
    text:
    map (rule: builtins.head (lib.splitString "\n}" rule)) (
      builtins.tail (lib.splitString "window-rule {\n" text)
    );
  generatedNiri = user: user.xdg.configFile."niri/generated.kdl".text or "";
in
{
  privacy = holds "privacy" (
    {
      # alice selects the owner's agent config, Git identity and LAN key. Her values show that the
      # absences below come from bob's selection, not from a mechanism that stopped working.
      "alice receives the owner's agent config, Git identity, keys and private clones" =
        alice.home.file ? ".claude/CLAUDE.md"
        && hasPackage alice "agent-sync"
        && alice.programs.git.settings.user.name == owner.git_username
        && mentions "/home/alice/.ssh/id_lan" (secretsOf alice)
        && mentions "/home/alice/.ssh/id_github" (secretsOf alice)
        && hasPackage alice "clone-repos";
      "bob receives no agent config" =
        !(bob.home.file ? ".claude/CLAUDE.md")
        && !(bob.home.file ? ".claude/skills")
        && !hasPackage bob "agent-sync";
      "bob receives no Git identity" = !(bob.programs.git.settings ? user);
      "bob receives no SSH key and no age key" =
        bob.home.activation ? secrets
        && builtins.all (needle: !mentions needle (secretsOf bob)) [
          "id_lan"
          "id_github"
          "SOPS_AGE_KEY_FILE"
          "age_key="
        ];
      "bob clones no private repository" = !hasPackage bob "clone-repos";
      "a user without Home Manager gets no home configuration" = !(fixture ? unmanaged);

      # The company PC has no company AI account, so it must hold none of the owner's private data (docs/architecture/wsl.md).
      "the company PC receives no personal agent config" =
        !(wslUser.home.file ? ".claude/CLAUDE.md")
        && !(wsl.environment.etc ? "claude-code/managed-settings.json")
        && !hasPackage wslUser "agent-sync";
      "the company PC has no personal SSH identity" =
        !mentions "IdentityFile" wsl.environment.etc."ssh/ssh_config".text;
      "the company PC decrypts no personal secret" =
        !mentions "SOPS_AGE_KEY_FILE" (secretsOf wslUser) && !mentions "age_key=" (secretsOf wslUser);
      "the company PC clones no private repository" = !hasPackage wslUser "clone-repos";

      # The cloud VM reads only the xsaved backup secret (docs/architecture/xsaved-oci.md).
      "the cloud VM clones no private repository" = !hasPackage ociUser "clone-repos";
      "the cloud VM receives no LAN key and not the personal secrets file" =
        !mentions "id_lan" (secretsOf ociUser) && !mentions "secrets/secrets.yaml" (secretsOf ociUser);
    }
    # The tailnet gate decides which devices reach a site; a port open on every interface would bypass it.
    // forEachHost "every port the tailnet gate guards is closed outside the tailnet" (
      host:
      !(host.systemd.services ? tailnet-gate-auth)
      || builtins.all (
        site:
        let
          port = builtins.match ".*:([0-9]+)" site;
        in
        port == null
        || !builtins.elem (lib.toInt (builtins.head port)) host.networking.firewall.allowedTCPPorts
      ) (lib.attrNames host.services.caddy.virtualHosts)
    )
    // forEachUser "every window placed in the Niri overlay is hidden from screen sharing" (
      u:
      builtins.all (
        rule: !mentions "open-in-overlay true" rule || mentions ''block-out-from "screencast"'' rule
      ) (windowRules (generatedNiri u.user))
    )
  );

  # A mount that fails during boot stops it in emergency mode.
  boot-safety = holds "boot-safety" (
    forEachHost "every mount below /home is nofail or requires the service that creates its source" (
      host:
      builtins.all (
        fs:
        !lib.hasPrefix "/home/" fs.mountPoint
        || builtins.elem "nofail" fs.options
        || builtins.any (
          option:
          let
            unit = lib.removePrefix "x-systemd.requires=" option;
          in
          option != unit && host.systemd.services ? ${lib.removeSuffix ".service" unit}
        ) fs.options
      ) (builtins.attrValues host.fileSystems)
    )
  );

  home-safety = holds "home-safety" (
    # Home Manager accepts an after or before that names no step, and then does not order the step.
    forEachUser "every activation step is ordered only against steps that exist" (
      u:
      builtins.all (
        step: builtins.all (dep: u.user.home.activation ? ${dep}) (step.after ++ step.before)
      ) (builtins.attrValues u.user.home.activation)
    )
    # ~/.config/nvim is a live link into the checkout; a file below it fails the home-manager-files build.
    // forEachUser "Home Manager places no file below ~/.config/nvim" (
      u:
      !builtins.any (f: f.enable && lib.hasPrefix ".config/nvim/" f.target) (
        builtins.attrValues u.user.home.file
      )
    )
    # ~/.claude/skills links into the agent config checkout; a file below it would be written into that repository.
    // forEachUser "Home Manager writes nothing through ~/.claude/skills" (
      u: !builtins.any (target: lib.hasPrefix ".claude/skills/" target) (lib.attrNames u.user.home.file)
    )
    # Without the guard, Home Manager moves the user's own entry to .bak and replaces it (docs/architecture/agent-config.md).
    // forEachUser "every managed agent skill entry is guarded" (
      u:
      builtins.all (target: builtins.elem target (u.user.homeFileGuard.targets or [ ])) (
        builtins.filter (
          target:
          target == ".claude/skills"
          || lib.hasPrefix ".local/share/agent-skills/" target
          || lib.hasPrefix ".codex/skills/" target
        ) (lib.attrNames u.user.home.file)
      )
    )
    # Seeding writes the distributed skeleton into the vault that clone-repos cloned (docs/architecture/memex-vault-skeleton.md).
    // forEachUser "a cloned memex vault is never seeded" (
      u:
      let
        memex = u.user.services.memex or { enable = false; };
      in
      !memex.enable
      || !hasPackage u.user "clone-repos"
      || !mentions memex.vaultDir
        (lib.findFirst (p: (p.name or "") == "clone-repos") null u.user.home.packages).text
      || (!memex.initializeVault && !(u.user.home.activation ? seedVault))
    )
    // forEachUser "every timer's service reports its failure" (
      u:
      !(u.user.systemd.user.services ? "notify-failure@")
      || builtins.all (
        timer:
        builtins.elem "notify-failure@%n.service" (
          u.user.systemd.user.services.${timer}.Unit.OnFailure or [ ]
        )
      ) (lib.attrNames u.user.systemd.user.timers)
    )
    # Activation after a garbage collection decrypts from the ciphertext, so the generation must keep it.
    // forEachUser "the secrets activation keeps its ciphertext in the generation" (
      u:
      !mentions "sops" (secretsOf u.user)
      || builtins.any (lib.hasSuffix ".yaml") (lib.attrNames (builtins.getContext (secretsOf u.user)))
    )
  );

  # Two generated files that must agree, where nothing else compares them.
  config-consistency = holds "config-consistency" (
    # nix-daemon connects through the Host block of the build machine's name.
    forEachHost "nix-daemon reaches every build machine through an SSH Host block" (
      host:
      builtins.all (
        m: mentions "Host ${m.hostName}\n" host.programs.ssh.extraConfig
      ) host.nix.buildMachines
    )
    # codex_policy writes the TOML by hand (docs/architecture/agent-config.md).
    // forEachHost "Codex reads the instructions of Claude Code as top-level TOML" (
      host:
      !(host.environment.etc ? "codex/config.toml")
      ||
        (builtins.fromTOML host.environment.etc."codex/config.toml".text).developer_instructions or null
        == (host.environment.etc."claude-code/CLAUDE.md".text or null)
    )
  );

  # Components stop a configuration that would overwrite files, write into another user's home or
  # configure a service that cannot work, instead of generating it.
  config-rejections =
    let
      reject =
        name: host: message:
        rejects { inherit name host message; };
    in
    pkgs.runCommand "config-rejections" {
      rejections = [
        (reject "duplicate-clone-destination" "test-duplicate-clone"
          "private_repos: duplicate clone destination"
        )
        (reject "clone-outside-home" "test-outside-clone" "personal_files: destinations must live below")
        (reject "duplicate-secret-destination" "test-duplicate-secret"
          "personal_files: duplicate secret destination"
        )
        (reject "secret-outside-home" "test-outside-secret" "personal_files: destinations must live below")
        (reject "duplicate-ssh-key-name" "test-ssh-duplicate" "personal_files: duplicate SSH key filename")
        (reject "ssh-key-name-collision" "test-ssh-collision" "secrets: duplicate SSH key filename")
        (reject "quaderno-archive-in-another-home" "test-quaderno-other-home"
          "quaderno: archive points to another user's home"
        )
        (reject "remote-build-to-itself" "test-remote-build-self"
          "remote_build: this host is the home server"
        )
        (reject "two-xsaved-servers-on-a-host" "test-xsaved-two-users"
          "xsaved: only one user per host can select serve_xsaved"
        )
        (rejects {
          name = "agent-config-outside-home";
          host = "test-agents";
          owner = owner // {
            agent_config_root = "../another-user/config";
          };
          message = "agent_links: mutable checkouts must belong";
        })
      ];
    } ''touch "$out"'';
}
