{
  inputs,
  # host name -> a file that declares a host besides those of hosts/ (tests/configurations.nix).
  extraHosts ? { },
  # Default DSL sources for hosts that do not override `from` (all real hosts share
  # hosts/purposes.dsl for purpose selection and hosts/facts.dsl for machine facts).
  from ? [
    ../props
    ../hosts/purposes.dsl
    ../hosts/facts.dsl
  ],
  facts ? { },
  owner ? import ../hosts/owner.nix,
}:
let
  inherit (inputs) nixpkgs home-manager;
  inherit (nixpkgs) lib;
  overlays =
    import ../overlays
    ++ [ (import ../overlays/unstable-packages.nix inputs) ]
    ++ [ (import ../overlays/neovim-tools.nix inputs) ]
    ++ [ (import ../overlays/zen-browser-mods.nix inputs) ]
    ++ [ (import ../overlays/llm-agents.nix inputs) ]
    ++ [ (import ../overlays/claude-history.nix inputs) ]
    ++ [ (import ../overlays/pstack-t3.nix inputs) ]
    ++ [ (import ../overlays/claude-code-node.nix) ]
    ++ [
      (_final: prev: {
        memex-vault-skeleton = inputs.memex-nix.packages.${prev.stdenv.hostPlatform.system}.vault-skeleton;
      })
    ];
  relative = path: lib.removePrefix "${toString ../.}/" (toString path);

  # Each directory of hosts/ with a default.nix declares the host of its name.
  hostFiles =
    lib.mapAttrs (name: _: ../hosts + "/${name}/default.nix") (
      lib.filterAttrs (
        name: type: type == "directory" && builtins.pathExists (../hosts + "/${name}/default.nix")
      ) (builtins.readDir ../hosts)
    )
    // extraHosts;

  declare =
    name: file:
    let
      fail = msg: throw "${relative file}: ${msg}";
      spec =
        let
          host = import file;
        in
        if host ? timezone then
          fail "timezone was removed. Select timezone(...) in the DSL."
        else if host ? locale then
          fail "locale was removed. Select locale(...) in the DSL."
        else if host ? purposes then
          fail "purposes was removed from host files. Select purposes in a DSL select block."
        else
          host;
      account =
        username: u:
        if u ? name || u ? home then
          fail "users.${username}: name and home are derived from the account key"
        else if u ? admin then
          fail "users.${username}.admin was removed. Select passwordless_rebuild in the DSL."
        else if u ? extra_groups then
          fail "users.${username}.extra_groups was removed. Use a rule that requires account.extraGroups."
        else if u ? shell then
          fail "users.${username}.shell was removed. Omit it for the default shell or use a rule that sets account.shell."
        else if u ? purposes then
          fail "users.${username}.purposes was removed from host files. Select purposes in a DSL select block."
        else
          u // { name = username; };
      users = lib.mapAttrsToList account (spec.users or { });
    in
    {
      file = relative file;
      from = spec.from or null;
      facts = spec.facts or { };
      modules = spec.modules or [ ];
      record =
        removeAttrs spec [
          "from"
          "facts"
          "modules"
        ]
        // {
          inherit users;
          hostname = spec.hostname or name;
        };
    };
  declarations = lib.mapAttrs declare hostFiles;
  hosts = lib.mapAttrs (_: d: d.record) declarations;
  platform = system: {
    linux = lib.hasSuffix "-linux" system;
    darwin = lib.hasSuffix "-darwin" system;
  };
  userValues =
    system: u:
    {
      home = (if (platform system).darwin then "/Users/" else "/home/") + u.name;
    }
    // u;
  machines = lib.mapAttrs (
    _: h:
    h
    // {
      users = map (userValues h.system) h.users;
    }
  ) hosts;

  # Assets imported by the repository's modules outside props/.
  assets = [
    ../projects
    ../secrets
    ../scripts/ci/flake-deploy.py
    ../scripts/ci/gcs-object.py
  ];

  # Compile the shared plan once per execution system. Test fixtures with their own `from`
  # compile independently so intentional conflicts stay isolated from the real hosts.
  compilePlan =
    executionSystem: sources: extraFacts:
    (inputs.purposes.lib.forSystem executionSystem).compile {
      from = sources ++ assets;
      facts = lib.recursiveUpdate facts extraFacts;
    };

  sharedPlans = lib.genAttrs (lib.unique (map (h: h.system) (lib.attrValues hosts))) (
    system: compilePlan system from { }
  );

  planFor =
    name: executionSystem:
    let
      d = declarations.${name};
    in
    if d.from != null then
      compilePlan executionSystem d.from d.facts
    else
      sharedPlans.${executionSystem} or (compilePlan executionSystem from { });

  argsOf = name: {
    inherit inputs machines;
    host = platform hosts.${name}.system // machines.${name};
  };

  # Reject home-manager configuration for any user with home_manager = false.
  unmanagedGuard =
    name: host:
    let
      unmanaged = map (u: u.name) (builtins.filter (u: !(u.home_manager or true)) host.users);
    in
    { config, ... }:
    {
      assertions =
        let
          leaked = builtins.filter (u: config.home-manager.users ? ${u}) unmanaged;
        in
        if leaked == [ ] then
          [ ]
        else
          throw "host ${name}: user ${builtins.head leaked}: home_manager = false, but selected rules configure a home";
    };

  hostPlan =
    name: executionSystem:
    let
      plan = planFor name executionSystem;
      inherit (machines.${name}) users;
      managed = user: user.home_manager or true;
    in
    {
      args = argsOf name;
      nixos = {
        imports = [
          (plan.nixos name)
          ../hosts/owner-options.nix
          { local.owner = owner; }
          (unmanagedGuard name machines.${name})
        ];
      };
      homes = lib.listToAttrs (
        map (
          user:
          lib.nameValuePair user.name (
            {
              _module.args.user = user;
              home.stateVersion = lib.mkDefault hosts.${name}.state_version;
            }
            // lib.optionalAttrs (user ? ssh_keys) { local.personalFiles.sshKeys = user.ssh_keys; }
          )
        ) (builtins.filter managed users)
      );
    };

  # What a host declaration means without any purpose: its name, its accounts and a Nix that reads this flake.
  hostModule = host: {
    networking.hostName = host.hostname;
    system.stateVersion = host.state_version;
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    users.users = lib.listToAttrs (
      map (
        account:
        lib.nameValuePair account.name {
          isNormalUser = true;
          description = account.description or account.name;
          initialPassword = account.initial_password or null;
          initialHashedPassword = account.initial_hashed_password or null;
          hashedPassword = account.hashed_password or null;
        }
      ) host.users
    );
  };

  standaloneHome =
    {
      machine,
      system,
      executionSystem,
      user,
      sources,
      extraFacts ? { },
      args,
      modules,
    }:
    let
      pkgs = import nixpkgs { inherit system overlays; };
      plan = compilePlan executionSystem sources extraFacts;
      inherit
        (import (pkgs.path + "/nixos/lib/utils.nix") {
          inherit lib pkgs;
          config = { };
        })
        escapeSystemdPath
        ;
      embedded = "/run/current-system/etc/systemd/system/home-manager-${escapeSystemdPath user.name}.service";
    in
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = args // {
        inherit user;
      };
      modules = [
        (plan.standalone machine user.name)
        ../hosts/owner-options.nix
        { local.owner = owner; }
        ({ lib, ... }: {
          home.username = user.name;
          home.homeDirectory = user.home;
          home.activation.purposesSingleOwner = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
            if [ -e ${lib.escapeShellArg embedded} ]; then
              echo ${lib.escapeShellArg "purposes: the NixOS configuration of this host already manages the home of ${user.name}"} >&2
              exit 1
            fi
          '';
        })
      ]
      ++ lib.optional (user ? ssh_keys) { local.personalFiles.sshKeys = user.ssh_keys; }
      ++ modules;
    };
in
rec {
  inherit
    overlays
    hosts
    declarations
    relative
    hostPlan
    from
    assets
    ;

  mkSystem =
    {
      hostname,
      modules ? [ ],
      executionSystem ? hosts.${hostname}.system,
    }:
    let
      plan = hostPlan hostname executionSystem;
    in
    nixpkgs.lib.nixosSystem {
      specialArgs = plan.args;
      modules = [
        {
          nixpkgs = {
            hostPlatform = hosts.${hostname}.system;
            inherit overlays;
          };
          system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
        }
        (hostModule machines.${hostname})
        ./systemd-ordering.nix
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            backupFileExtension = "bak";
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = plan.args;
            # The owner option reaches every managed account's home, where the selected
            # home modules read it (hosts/owner-options.nix declares it, this sets its value).
            sharedModules = [
              ../hosts/owner-options.nix
              { local.owner = owner; }
            ];
            users = plan.homes;
          };
        }
        plan.nixos
      ]
      ++ declarations.${hostname}.modules
      ++ modules;
    };

  configurationsFor =
    executionSystem:
    let
      forKind =
        kind: make:
        lib.mapAttrs (
          name: host: make name (if executionSystem == null then host.system else executionSystem)
        ) (lib.filterAttrs (_: h: (h.kind or null) == kind) hosts);
    in
    {
      nixosConfigurations = forKind "nixos" (
        hostname: system:
        mkSystem {
          inherit hostname;
          executionSystem = system;
        }
      );
      homeConfigurations = forKind "home" (
        name: system:
        mkHome {
          inherit name;
          executionSystem = system;
        }
      );
    };

  mkHome =
    {
      name,
      modules ? [ ],
      executionSystem ? hosts.${name}.system,
    }:
    let
      inherit (hosts.${name}) system users state_version;
      user = builtins.head users;
      d = declarations.${name};
    in
    if builtins.length users != 1 || !(user.home_manager or true) then
      throw "host ${name}: a standalone home has exactly one user, managed by Home Manager"
    else
      standaloneHome {
        machine = name;
        inherit system executionSystem;
        sources = if d.from != null then d.from else from;
        extraFacts = d.facts;
        user = userValues system user;
        args = argsOf name;
        modules = [
          { home.stateVersion = lib.mkDefault state_version; }
        ]
        ++ d.modules
        ++ modules;
      };

  homeConfiguration =
    {
      machine ? "local",
      system,
      executionSystem ? system,
      user,
      from,
      facts ? { },
      props ? [ ],
      modules ? [ ],
    }:
    let
      unavailable =
        name:
        throw "user ${user.name}: a selected module reads ${name}, which flake_public gives only to the hosts it declares";
    in
    standaloneHome {
      inherit machine system executionSystem modules;
      sources = [ ../props ] ++ props ++ lib.toList from;
      extraFacts = facts;
      user = userValues system user;
      args = {
        inherit inputs;
        host = platform system // {
          inherit system;
        };
      }
      // lib.genAttrs [ "machines" "owner" ] unavailable;
    };
}
