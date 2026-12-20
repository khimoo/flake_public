{
  inputs,
  # host name -> a file that declares a host besides those of hosts/ (tests/default.nix).
  extraHosts ? { },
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
      # Hosts and users may carry arbitrary inputs for their modules. Reject only
      # retired settings whose values would otherwise be silently ignored.
      spec =
        let
          host = import file;
        in
        if host ? timezone then
          fail "timezone was removed. Select timezone(...) in the host's purposes."
        else if host ? locale then
          fail "locale was removed. Select locale(...) in the host's purposes."
        else
          host;
      account =
        username: u:
        if u ? name || u ? home then
          fail "users.${username}: name and home are derived from the account key"
        else if u ? admin then
          fail "users.${username}.admin was removed. Omit it for false. For true, select passwordless_rebuild (includes system_administration)."
        else if u ? extra_groups then
          fail "users.${username}.extra_groups was removed. Use a rule that requires account.extraGroups."
        else if u ? shell then
          fail "users.${username}.shell was removed. Omit it for the default shell or use a rule that sets account.shell."
        else
          u
          // {
            name = username;
            purposes = u.purposes or [ ];
          };
      users = lib.mapAttrsToList account (spec.users or { });
    in
    {
      file = relative file;
      inherit (spec) from;
      modules = spec.modules or [ ];
      record =
        removeAttrs spec [
          "from"
          "modules"
        ]
        // {
          inherit users;
          hostname = spec.hostname or name;
          purposes = spec.purposes or [ ];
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
    // removeAttrs u [ "purposes" ];
  machines = lib.mapAttrs (
    _: h:
    removeAttrs h [ "purposes" ]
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
  # What the free variables of the rules (@system, @account, @hm, @user) mean in each selection.
  # A host selection binds no user, so a rule that needs one fails there.
  forHost = {
    system.path = [ ];
  };
  forUser =
    name:
    forHost
    // {
      account.path = [
        "users"
        "users"
        name
      ];
      hm.path = [
        "home-manager"
        "users"
        name
      ];
      user = name;
    };
  choose = u: {
    args = forUser u.name;
    select = u.purposes;
  };
  publicFile = "purposes/requirements.json";

  # Compile all destinations together, while keeping each selection's report
  # for diagnostics and discovery of services offered by other accounts.
  compileOn =
    executionSystem:
    let
      purposes = inputs.purposes.lib.forSystem executionSystem;
    in
    lib.mapAttrs (
      _: d:
      let
        inherit (d.record) users;
        result = purposes.compile {
          from = d.from ++ assets;
          selections = [
            {
              select = d.record.purposes;
              args = forHost;
            }
          ]
          ++ map choose users;
        };
      in
      {
        inherit result;
        host = builtins.head result.plans;
        users = lib.listToAttrs (
          lib.imap0 (i: u: lib.nameValuePair u.name (builtins.elemAt result.plans (i + 1))) users
        );
      }
    ) declarations;
  # Cross-host service discovery demands the same reports repeatedly.
  nativePlans = lib.genAttrs (lib.unique (map (h: h.system) (lib.attrValues hosts))) compileOn;
  plansWith = system: nativePlans.${system} or (compileOn system);

  argsOf = plans: name: {
    inherit inputs machines owner;
    host = platform hosts.${name}.system // machines.${name};
    selections = lib.mapAttrs (_: p: {
      all = p.result.selected;
      users = lib.mapAttrs (_: x: x.selected) p.users;
    }) plans;
  };

  hostPlan =
    name: executionSystem:
    let
      plans = plansWith executionSystem;
      plan = plans.${name};
      inherit (machines.${name}) users;
      managed = user: user.home_manager or true;
      validate =
        user:
        let
          needsHome = item: lib.take 3 item.path == (forUser user.name).hm.path;
          selected = plan.users.${user.name};
        in
        if managed user || !builtins.any needsHome (selected.facts ++ selected.unsafe) then
          true
        else
          throw "host ${name}: user ${user.name}: home_manager = false, but these selected rules configure a home: ${lib.concatStringsSep ", " selected.selected}";
    in
    assert builtins.all validate users;
    {
      args = argsOf plans name;
      public = inputs.purposes.lib.publicRequirements {
        inherit (plan.result) facts;
        paths = [ "programs.nix-ld.enable" ];
      };
      nixos = plan.result.module;
      homes = lib.listToAttrs (
        map (
          user:
          lib.nameValuePair user.name {
            _module.args.user = user;
            home.stateVersion = lib.mkDefault hosts.${name}.state_version;
          }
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
      system,
      executionSystem,
      user,
      from,
      select,
      args,
      modules,
    }:
    let
      pkgs = import nixpkgs { inherit system overlays; };
      bindings = forUser user.name;
      plan = (inputs.purposes.lib.forSystem executionSystem).compile {
        inherit select;
        args = bindings;
        from = from ++ assets;
        localRoot = bindings.hm.path;
      };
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
        plan.module
        ({ lib, ... }: {
          home.username = user.name;
          home.homeDirectory = user.home;
          home.activation = {
            purposesSingleOwner = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
              if [ -e ${lib.escapeShellArg embedded} ]; then
                echo ${lib.escapeShellArg "purposes: the NixOS configuration of this host already manages the home of ${user.name}"} >&2
                exit 1
              fi
            '';
          }
          // lib.optionalAttrs (plan.external != [ ]) {
            purposesRequirements = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
              ${
                inputs.purposes.lib.requirementsCheck {
                  inherit pkgs;
                  facts = plan.external;
                }
              } /run/current-system/etc/${publicFile}
            '';
          };
        })
      ]
      ++ modules;
    };
in
rec {
  inherit
    overlays
    hosts
    declarations
    plansWith
    relative
    hostPlan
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
          environment.etc.${publicFile}.text = builtins.toJSON plan.public;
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
    in
    if builtins.length users != 1 || !(user.home_manager or true) || hosts.${name}.purposes != [ ] then
      throw "host ${name}: a standalone home has exactly one user, managed by Home Manager, and no host purposes"
    else
      standaloneHome {
        inherit system executionSystem;
        inherit (declarations.${name}) from;
        user = userValues system user;
        select = user.purposes;
        args = argsOf (plansWith executionSystem) name;
        modules = [
          { home.stateVersion = lib.mkDefault state_version; }
        ]
        ++ declarations.${name}.modules
        ++ modules;
      };

  homeConfiguration =
    {
      system,
      executionSystem ? system,
      user,
      purposes,
      props ? [ ],
      modules ? [ ],
    }:
    let
      unavailable =
        name:
        throw "user ${user.name}: a selected module reads ${name}, which flake_public gives only to the hosts it declares";
    in
    standaloneHome {
      inherit system executionSystem modules;
      user = userValues system user;
      from = [ ../props ] ++ props;
      select = purposes;
      args = {
        inherit inputs;
        host = platform system // {
          inherit system;
        };
      }
      // lib.genAttrs [ "machines" "owner" "selections" ] unavailable;
    };
}
