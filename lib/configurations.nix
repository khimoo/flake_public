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

  # A host file is a function of framework that returns framework.host { props; ... }. It takes no
  # pkgs or config, so the flake reads the names, systems and users of the hosts without evaluating them.
  framework.host =
    args:
    let
      props = args.props or null;
    in
    if !(builtins.isList props) || props == [ ] || !builtins.all builtins.isPath props then
      throw "framework.host: props must list the paths of the DSL files and directories, such as [ ../../props ]"
    else
      {
        inherit props;
        record = removeAttrs args [ "props" ];
      };

  validate =
    file: record:
    let
      users = record.users or null;
      names = map (u: u.name or null) users;
      fail = msg: throw "${file}: ${msg}";
      checkUser =
        u:
        if !builtins.isAttrs u then
          fail "each entry of users must be an attribute set"
        else if !builtins.isString (u.name or null) || u.name == "" then
          fail "each entry of users needs a name"
        else if !builtins.isList (u.purposes or null) || !builtins.all builtins.isString u.purposes then
          fail "user ${u.name} has no purposes (write purposes = [ ] to select none)"
        else if u ? home then
          fail "user ${u.name}: home is set from the name and the system"
        else
          u;
    in
    if !builtins.isString (record.system or null) then
      fail "system must name the platform, such as \"x86_64-linux\""
    else if record ? purposes then
      fail "purposes belongs to each entry of users, not to the host"
    else if record ? linux || record ? darwin then
      fail "linux and darwin are set from the system"
    else if !builtins.isString (record.machine or "") then
      fail "machine must name a rule"
    else if !builtins.isList users || users == [ ] then
      fail "users must list at least one user"
    else if builtins.length (lib.unique names) != builtins.length names then
      fail "a user is listed twice"
    else
      record // { users = map checkUser users; };

  declarations = builtins.mapAttrs (
    _: file:
    let
      declared = import file { inherit framework; };
    in
    if !(builtins.isAttrs declared && declared ? record && declared ? props) then
      throw "${relative file}: a host file returns framework.host { props = [ ... ]; ... }"
    else
      declared
      // {
        file = relative file;
        record = validate (relative file) declared.record;
      }
  ) hostFiles;
  hosts = lib.mapAttrs (_: d: d.record) declarations;

  withoutPurposes = map (u: removeAttrs u [ "purposes" ]);
  # Every host's values, which modules read as machines. The purposes stay out: a module learns what a
  # host selects only through selections.
  machines = lib.mapAttrs (
    _: h:
    removeAttrs h [
      "machine"
      "users"
    ]
    // {
      users = withoutPurposes h.users;
    }
  ) hosts;

  # One plan per user: the machine of the host and the user's purposes, compiled with the package
  # set of the host's system. A user of a host without a machine and with no purposes selects nothing.
  plansWith =
    pkgs:
    lib.mapAttrs (
      _: d:
      let
        machine = d.record.machine or null;
        compile =
          calls:
          if calls == [ ] then
            null
          else
            inputs.purposes.lib.compile {
              inherit pkgs;
              inherit (d) props;
              purposes = calls;
            };
        machineCalls = lib.optional (machine != null) machine;
        machinePlan = compile machineCalls;
      in
      {
        inherit machine;
        # The rules the machine leads to are the facts a rule can assume on this host.
        facts =
          if machinePlan == null then
            [ ]
          else
            map (n: n.call.name) (builtins.filter (n: n.call.args == [ ]) machinePlan.report.nodes);
        users = builtins.listToAttrs (
          map (u: lib.nameValuePair u.name (compile (machineCalls ++ u.purposes))) d.record.users
        );
      }
    ) declarations;
  systems = lib.unique (map (h: h.system) (builtins.attrValues hosts));
  plansOn = lib.genAttrs systems (system: plansWith nixpkgs.legacyPackages.${system});

  # selections.<host>.<user>: the rules that user's plan selects. Modules find the hosts that offer a
  # service here instead of naming them in host files.
  selectionsOf =
    plans:
    lib.mapAttrs (
      _: p:
      lib.mapAttrs (
        _: plan:
        if plan == null then
          [ ]
        else
          lib.unique (lib.sort lib.lessThan (map (n: n.call.name) plan.report.nodes))
      ) p.users
    ) plans;

  at = l: "${relative l.file}:${toString l.line}:${toString l.column}";
  # A call as the DSL spells it.
  callText =
    c:
    let
      literal =
        v:
        if builtins.isList v then
          "[${lib.concatMapStringsSep ", " literal v}]"
        else if builtins.isAttrs v then
          v.ref
        else
          builtins.toJSON v;
    in
    if c.args == [ ] then c.name else "${c.name}(${lib.concatMapStringsSep ", " literal c.args})";

  # The modules of a plan by scope, named by the suffix of each unsafe file.
  scopeOf =
    path:
    let
      name = baseNameOf path;
    in
    if lib.hasSuffix ".nixos.nix" name then
      "nixos"
    else if lib.hasSuffix ".home.nix" name then
      "home"
    else if lib.hasSuffix ".user.nix" name then
      "user"
    else
      throw "${relative path}: an unsafe file ends with .nixos.nix (the host's NixOS), .home.nix (the user's Home Manager) or .user.nix (a function from the user to a NixOS module)";
  unsafeIn =
    scope: plan: if plan == null then [ ] else builtins.filter (p: scopeOf p == scope) plan.unsafe;
  nodesOf = plan: if plan == null then [ ] else plan.report.nodes;
  # The facts of the selected calls of one scope. A list option takes its members in the order of
  # the calls' spelling, each call once.
  factsIn =
    scope: nodes:
    let
      calls = builtins.attrValues (
        builtins.listToAttrs (map (n: lib.nameValuePair (callText n.call) n) nodes)
      );
    in
    map (f: f // { path = lib.tail (lib.splitString "." f.path); }) (
      builtins.filter (
        f:
        let
          prefix = builtins.head (lib.splitString "." f.path);
        in
        if
          !(builtins.elem prefix [
            "nixos"
            "home"
          ])
          || !lib.hasInfix "." f.path
        then
          throw "purposes: ${f.path} needs the prefix nixos. or home."
        else
          prefix == scope
      ) (lib.concatMap (n: n.direct.facts) calls)
    );
  # List options merge their definitions in the order the module system collects modules: breadth
  # first, then in import order. Every unsafe module sits one import below its scope's module, and the
  # modules are ordered by file name, so the order stays when a feature moves to another directory.
  byName = lib.sort (a: b: a.name < b.name);
  requirements =
    facts:
    lib.optional (facts != [ ]) {
      _file = "purposes requirements";
      imports = [ (inputs.purposes.lib.moduleFor (lib.unique facts)) ];
    };

  # Everything one host needs from the plans. system selects the package set that compiles them.
  hostPlan =
    name: system:
    let
      plans = plansOn.${system};
      p = plans.${name};
      record = hosts.${name};
      isDarwin = lib.hasSuffix "-darwin" record.system;
      host = {
        linux = lib.hasSuffix "-linux" record.system;
        darwin = isDarwin;
      }
      // removeAttrs record [ "machine" ]
      // {
        users = withoutPurposes record.users;
      };
      userValues =
        u:
        {
          inherit (u) name;
          home = (if isDarwin then "/Users/" else "/home/") + u.name;
        }
        // removeAttrs u [ "purposes" ];
      checked =
        u:
        let
          plan = p.users.${u.name};
          missing = lib.subtractLists p.facts (if plan == null then [ ] else plan.assumptions);
          assumedBy =
            fact:
            lib.concatMapStringsSep ", " (n: "${callText n.call} (${at n.location})") (
              builtins.filter (n: builtins.elem fact n.direct.assumptions) plan.report.nodes
            );
        in
        if missing != [ ] then
          throw "host ${name}: user ${u.name}: ${assumedBy (builtins.head missing)} assumes ${builtins.head missing}, which the machine ${
            if p.machine == null then "(none)" else p.machine
          } does not lead to; select it only on a machine whose rules lead to ${builtins.head missing}"
        else
          plan;
      plansOf = lib.listToAttrs (map (u: lib.nameValuePair u.name (checked u)) record.users);
      # A module of one user's scope receives that user's values as its argument user. The values
      # differ per user, so they cannot be a module argument of the whole configuration, and an
      # argument set in config would make the shape of these modules depend on config.
      forUser =
        u: path:
        let
          f = import path;
          args = builtins.functionArgs f;
        in
        {
          key = "${toString path}#${u.name}";
          _file = toString path;
          imports = [
            (
              if builtins.isFunction f && args ? user then
                lib.setFunctionArgs (a: f (a // { user = userValues u; })) (removeAttrs args [ "user" ])
              else
                f
            )
          ];
        };
      userModule = u: path: {
        name = baseNameOf path;
        module = forUser u path;
      };
    in
    {
      inherit host;
      users = lib.listToAttrs (map (u: lib.nameValuePair u.name (userValues u)) record.users);
      args = {
        inherit
          inputs
          host
          machines
          owner
          ;
        selections = selectionsOf plans;
      };
      nixos = {
        imports =
          map (e: e.module) (
            byName (
              map (path: {
                name = baseNameOf path;
                module = {
                  key = "purposes:${toString path}";
                  _file = toString path;
                  imports = [ path ];
                };
              }) (lib.unique (lib.concatMap (unsafeIn "nixos") (builtins.attrValues plansOf)))
              ++ lib.concatMap (u: map (userModule u) (unsafeIn "user" plansOf.${u.name})) record.users
            )
          )
          ++ requirements (factsIn "nixos" (lib.concatMap nodesOf (builtins.attrValues plansOf)));
      };
      homes = lib.listToAttrs (
        map (
          u:
          let
            plan = plansOf.${u.name};
          in
          lib.nameValuePair u.name {
            imports =
              map (forUser u) (lib.sort (a: b: baseNameOf a < baseNameOf b) (unsafeIn "home" plan))
              ++ requirements (factsIn "home" (nodesOf plan));
          }
        ) record.users
      );
    };
in
rec {
  inherit
    overlays
    hosts
    hostFiles
    declarations
    machines
    plansWith
    plansOn
    selectionsOf
    callText
    relative
    scopeOf
    hostPlan
    ;

  mkSystem =
    {
      hostname,
      modules ? [ ],
    }:
    let
      inherit (hosts.${hostname}) system users state_version;
      plan = hostPlan hostname system;
    in
    nixpkgs.lib.nixosSystem {
      specialArgs = plan.args;
      modules = [
        {
          nixpkgs = {
            hostPlatform = system;
            inherit overlays;
          };
          system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
        }
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            extraSpecialArgs = plan.args;
            users = builtins.listToAttrs (
              map (user: {
                name = user.name;
                value = {
                  imports = [ plan.homes.${user.name} ];
                  home.stateVersion = lib.mkDefault state_version;
                };
              }) (builtins.filter (user: user.home_manager or true) users)
            );
          };
        }
        plan.nixos
      ]
      ++ modules;
    };

  nixosHosts = lib.mapAttrs (hostname: _: mkSystem { inherit hostname; }) (
    lib.filterAttrs (_: h: (h.kind or null) == "nixos") hosts
  );

  homeHosts = lib.mapAttrs (name: _: mkHome { inherit name; }) (
    lib.filterAttrs (_: h: (h.kind or null) == "home") hosts
  );

  mkHome =
    {
      name,
      modules ? [ ],
    }:
    let
      host = hosts.${name};
      inherit (host) system;
      username = (builtins.head host.users).name;
      plan = hostPlan name system;
    in
    home-manager.lib.homeManagerConfiguration {
      pkgs = import nixpkgs { inherit system overlays; };
      extraSpecialArgs = plan.args;
      modules = [
        (
          { lib, pkgs, ... }:
          {
            home.username = username;
            home.homeDirectory =
              if pkgs.stdenv.hostPlatform.isDarwin then "/Users/${username}" else "/home/${username}";
            home.stateVersion = lib.mkDefault host.state_version;
          }
        )
        plan.homes.${username}
      ]
      ++ modules;
    };
}
