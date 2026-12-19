# Exports what the purposes CLI reads, as JSON-safe data.
#   elements: static metadata of every ground call of the props and every component
#   hosts:    per host: its declaration file and the values that select its components
#   files:    the repository files the host declarations and the props consist of
#   plans:    per requested host: the static plan (selections and reasons) and, for a NixOS host
#             of the flake, the settings each component returns there
# The settings come from the same component functions the modules call, run with the module
# arguments of the evaluated host, so the diagnostics keep no copy of the configuration.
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
  names = import (root + "/lib/purpose-names.nix");
  configurations = import (root + "/lib/configurations.nix") { inherit inputs; };
  purposes = configurations.purposesFor pkgs;
  inherit (purposes) declarations;
  configs = lib.mapAttrs (name: _: purposes.configOf name) declarations;
  show = import ./show.nix lib {
    maxDepth = 64;
    maxAttrs = 100000;
  };

  # Kind, needs, role and parameters do not depend on the module arguments of the file.
  shapeOf =
    raw:
    if builtins.isFunction raw then
      raw (lib.mapAttrs (_: _: null) (builtins.functionArgs raw))
    else
      raw;
  params =
    e: field:
    if e ? ${field} then
      lib.subtractLists names.injected (builtins.attrNames (builtins.functionArgs e.${field}))
    else
      [ ];

  component =
    config: name: node:
    let
      e = if config.definitions ? ${name} then shapeOf config.definitions.${name} else { };
      readParams = lib.unique (lib.concatMap (params e) ([ "public" ] ++ names.settings));
      writeParams = params e "writes";
    in
    {
      file = config.sources.${name} or null;
      inherit (node) location;
      kind = e.kind or "";
      virtual = false;
      role = e.role or false;
      needs = e.needs or [ ];
      requires = node.calls;
      # Nix cannot tell which parameters a function body reads, or which parameters of writes
      # are targets, so every parameter counts as read and every component parameter of writes as written.
      reads = lib.unique (lib.sort lib.lessThan (readParams ++ writeParams));
      inherit readParams;
      writes = lib.sort lib.lessThan (lib.subtractLists names.virtual writeParams);
    };
  virtual = lib.genAttrs names.virtual (name: {
    file = null;
    location = null;
    kind = "";
    virtual = true;
    role = false;
    needs = [ ];
    requires = [ ];
    reads = [ ];
    readParams = [ ];
    writes = [ ];
  });
  # Hosts that list the same props share one config, and a call means the same rule in each.
  elements = lib.foldl' (
    acc: config: acc // lib.mapAttrs (component config) config.nodes
  ) { } (builtins.attrValues configs);

  hosts = lib.mapAttrs (_: d: {
    inherit (d) file;
    system = d.record.system or null;
    machine = d.record.machine or "";
    users = map (u: {
      name = u.name or null;
      purposes = u.purposes or [ ];
    }) (d.record.users or [ ]);
  }) declarations;
  files = lib.unique (
    lib.sort lib.lessThan (
      [ "hosts/owner.nix" ]
      ++ lib.concatMap (name: [ declarations.${name}.file ] ++ configs.${name}.dslFiles) (
        builtins.attrNames declarations
      )
      ++ lib.concatMap (config: builtins.attrValues config.sources) (builtins.attrValues configs)
    )
  );

  # Settings as { path; value; } rows: attribute paths down to the values, through mkIf, mkMerge and
  # priorities. imports are kept apart.
  rows =
    prefix: v:
    if builtins.isAttrs v && v ? _type then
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
  settingsOf =
    class: m:
    let
      settings = removeAttrs m [ "imports" ];
    in
    {
      # A component that only imports modules has no rows.
      ${class} = if settings == { } then [ ] else rows [ ] settings;
      "${class}_imports" = m.imports or [ ];
    };
  joined =
    a: b:
    lib.zipAttrsWith (_: lib.concatLists) [
      a
      b
    ];

  planFor =
    name:
    let
      plan = purposes.planHost name;
      modules = purposes.modules name;
      facts =
        class: element:
        map (fact: {
          path = lib.tail (lib.splitString "." fact.path);
          inherit (fact) op value;
        }) (builtins.filter (fact: lib.hasPrefix "${class}." fact.path) configs.${name}.nodes.${element}.facts);
      host = flake.nixosConfigurations.${name} or null;
      nixosOutputs =
        if host == null then
          { }
        else
          modules.outputs.nixos {
            inherit (host) config;
            inherit (host) pkgs;
            lib = host.pkgs.lib;
            inherit inputs;
          };
      homeOutputs =
        user:
        let
          hm = host.options.home-manager.users.valueMeta.attrs.${user}.configuration or null;
        in
        if hm == null then
          { }
        else
          modules.outputs.homes.${user} {
            inherit (hm) config;
            inherit (hm._module.args) pkgs;
            inherit (hm._module.specialArgs) lib;
            inherit inputs;
          };
      nixosSettings = lib.mapAttrs (
        _: out:
        lib.foldl' joined { } (
          lib.optional (out ? host) (settingsOf "nixos" out.host)
          ++ map (settingsOf "nixos") (builtins.attrValues (out.users or { }))
        )
      ) nixosOutputs;
      elements = lib.genAttrs plan.selected (
        element:
        joined (nixosSettings.${element} or { }) {
          nixos = facts "nixos" element;
        }
      );
      users = lib.mapAttrs (
        user: u:
        let
          homes = homeOutputs user;
        in
        {
          inherit (u) purposes reasons;
          generated = u.selected;
          elements = lib.genAttrs u.selected (
            element:
            joined (lib.optionalAttrs (homes ? ${element}) (settingsOf "home" homes.${element})) {
              home = facts "home" element;
            }
          );
        }
      ) plan.users;
      optionsOf =
        out:
        lib.concatMap (class: map (s: "${class}:${lib.concatStringsSep "." s.path}") (out.${class} or [ ]))
          [
            "home"
            "nixos"
          ];
    in
    {
      inherit (plan) host system machine;
      generated = plan.selected;
      inherit elements users;
      graph = lib.genAttrs plan.selected (element: {
        options = lib.unique (
          lib.sort lib.lessThan (
            optionsOf elements.${element}
            ++ lib.concatMap (u: optionsOf u.elements.${element} or { }) (builtins.attrValues users)
          )
        );
      });
    };
in
{
  elements = elements // virtual;
  inherit hosts files;
  plans = lib.genAttrs plans (
    name:
    let
      plan = planFor name;
    in
    # Forcing the plan first lets its rejection reach the user instead of becoming { $error }.
    builtins.seq plan.generated (show plan)
  );
}
