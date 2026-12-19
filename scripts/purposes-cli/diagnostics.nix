# Exports what the purposes CLI reads, as JSON-safe data.
#   elements: every call some user's plan selects: where its rule is written, the calls it requires, the
#             assumptions it makes, the unsafe files it names and the requirements it declares
#   hosts:    per host: its declaration file, system, machine, and each user's purposes and selected calls
#   files:    the repository files the host declarations and the props consist of
#   plans:    per requested NixOS host of the flake: what each selected call's unsafe modules define there
# The settings come from the modules the host imports, called with the module arguments of the evaluated
# host, so the diagnostics keep no copy of the configuration. The plans are compiled with the package set
# of this machine, so no host's system needs a builder.
{
  repo,
  plans ? [ ],
}:
let
  root = /. + repo;
  flake = builtins.getFlake repo;
  inherit (flake) inputs;
  pkgs = inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
  inherit (pkgs) lib;
  configurations = import (root + "/lib/configurations.nix") { inherit inputs; };
  inherit (configurations) declarations callText relative;
  compiled = configurations.plansWith pkgs;
  show = import ./show.nix lib {
    maxDepth = 64;
    maxAttrs = 100000;
  };

  nodesOf = plan: if plan == null then [ ] else plan.report.nodes;
  allNodes = lib.concatMap (p: lib.concatMap nodesOf (builtins.attrValues p.users)) (
    builtins.attrValues compiled
  );
  at = l: "${relative l.file}:${toString l.line}:${toString l.column}";
  elements = builtins.listToAttrs (
    map (
      n:
      lib.nameValuePair (callText n.call) {
        location = at n.location;
        requires = map callText n.calls;
        assumptions = n.direct.assumptions;
        unsafe = map relative n.direct.unsafe;
        facts = map (f: {
          inherit (f) op value;
          path = lib.splitString "." f.path;
        }) n.direct.facts;
      }
    ) allNodes
  );

  hosts = lib.mapAttrs (name: d: {
    inherit (d) file;
    inherit (d.record) system;
    machine = d.record.machine or "";
    users = map (u: {
      inherit (u) name purposes;
      selected = map (n: callText n.call) (nodesOf compiled.${name}.users.${u.name});
    }) d.record.users;
  }) declarations;
  files = lib.unique (
    lib.sort lib.lessThan (
      [ "hosts/owner.nix" ]
      ++ map (d: d.file) (builtins.attrValues declarations)
      ++ lib.concatMap (n: [ (relative n.location.file) ] ++ map relative n.direct.unsafe) allNodes
    )
  );

  # Settings as { path; value; } rows: attribute paths down to the values, through mkIf, mkMerge and
  # priorities. imports are kept apart.
  rows =
    prefix: v:
    # Empty definitions have no option path. Looking up [] would serialize the entire configuration.
    # Assertion messages can refer to values that exist only when the assertion fails.
    if (prefix == [ ] && v == { }) || prefix == [ "assertions" ] then
      [ ]
    else if builtins.isAttrs v && v ? _type then
      if v._type == "merge" then
        lib.concatMap (rows prefix) v.contents
      else if
        builtins.elem v._type [
          "if"
          "override"
          "order"
        ]
      then
        rows prefix v.content
      else
        [
          {
            path = prefix;
            value = v;
          }
        ]
    else if
      builtins.isAttrs v && v != { } && !lib.isDerivation v && !(v ? outPath) && !(v ? __toString)
    then
      lib.concatLists (lib.mapAttrsToList (k: x: rows (prefix ++ [ k ]) x) v)
    else
      [
        {
          path = prefix;
          value = v;
        }
      ];
  # What one module file defines, called with the arguments of the evaluated configuration.
  defined =
    available: file:
    let
      f = import (root + "/${file}");
      m =
        if builtins.isFunction f then
          f (builtins.intersectAttrs (builtins.functionArgs f) available)
        else
          f;
      settings =
        if m ? config || m ? options then
          m.config or { }
        else
          removeAttrs m [
            "imports"
            "_file"
            "key"
          ];
    in
    {
      rows = map (r: r // { inherit file; }) (rows [ ] settings);
      imports = m.imports or [ ];
    };
  argsOf =
    configuration:
    {
      lib = configuration._module.specialArgs.lib or configuration._module.args.pkgs.lib;
    }
    // configuration._module.args
    // configuration._module.specialArgs
    // {
      inherit (configuration) config options;
    };
  joined =
    lib.foldl'
      (acc: x: {
        rows = acc.rows ++ x.rows;
        imports = acc.imports ++ x.imports;
      })
      {
        rows = [ ];
        imports = [ ];
      };
  scope = suffix: file: lib.hasSuffix suffix file;
  facts =
    class: element:
    map (f: f // { path = lib.tail f.path; }) (
      builtins.filter (f: builtins.head f.path == class) elements.${element}.facts
    );

  planFor =
    name:
    let
      host = flake.nixosConfigurations.${name} or null;
      plan = configurations.hostPlan name builtins.currentSystem;
      users = hosts.${name}.users;
      hostArgs = argsOf host;
      homeArgs =
        user:
        let
          hm = host.options.home-manager.users.valueMeta.attrs.${user}.configuration or null;
        in
        if hm == null then null else argsOf hm // { user = plan.users.${user}; };
      selected = lib.unique (lib.concatMap (u: u.selected) users);
      nixosOf =
        element:
        joined (
          map (defined hostArgs) (builtins.filter (scope ".nixos.nix") elements.${element}.unsafe)
          ++ lib.concatMap (
            u:
            lib.optionals (builtins.elem element u.selected) (
              map (defined (hostArgs // { user = plan.users.${u.name}; })) (
                builtins.filter (scope ".user.nix") elements.${element}.unsafe
              )
            )
          ) users
        );
      homeOf =
        user: element:
        let
          available = homeArgs user;
        in
        if available == null then
          {
            rows = [ ];
            imports = [ ];
          }
        else
          joined (map (defined available) (builtins.filter (scope ".home.nix") elements.${element}.unsafe));
    in
    {
      inherit name;
      inherit (hosts.${name}) system machine;
      elements = lib.genAttrs selected (
        element:
        let
          out =
            if host == null then
              {
                rows = [ ];
                imports = [ ];
              }
            else
              nixosOf element;
        in
        {
          nixos = out.rows ++ facts "nixos" element;
          nixos_imports = out.imports;
        }
      );
      users = lib.listToAttrs (
        map (
          u:
          lib.nameValuePair u.name {
            elements = lib.genAttrs u.selected (
              element:
              let
                out = homeOf u.name element;
              in
              {
                home = out.rows ++ facts "home" element;
                home_imports = out.imports;
              }
            );
          }
        ) users
      );
    };
in
{
  inherit elements hosts files;
  plans = lib.genAttrs plans (
    name:
    let
      plan = planFor name;
    in
    # Forcing the plan first lets its rejection reach the user instead of becoming { $error }.
    builtins.seq plan.elements (show plan)
  );
}
