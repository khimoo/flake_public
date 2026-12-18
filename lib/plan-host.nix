# The static plan of one host: which ground calls each user selects and why, the requirements
# of those calls, and the checks of rules A and B that need no element value. Element functions
# run later, in the modules of element-modules.nix.
#
# declarations: host name -> { file; props; record }, from framework.host in each host file.
# configOf: host name -> the compiled props of that host (purpose-config.nix):
#   nodes: ground call -> { call; rule = { name; args }; location; calls; facts; leaves; unsafe },
#     from purpose-plan. unsafe lists the files the call's own clauses name with unsafe("<file>.nix").
#   sources: component name -> the file its rule names; definitions: the value of that file.
{
  lib,
  host,
  declarations,
  configOf,
  owner,
}:
let
  inherit (builtins)
    all
    any
    attrNames
    concatStringsSep
    elem
    filter
    foldl'
    functionArgs
    head
    isAttrs
    isFunction
    isList
    isString
    length
    listToAttrs
    mapAttrs
    seq
    ;
  names = import ./purpose-names.nix;

  sortStrings = lib.sort (a: b: a < b);
  checked = checks: value: foldl' (acc: c: seq c acc) value checks;
  fail = cond: msg: if cond then throw msg else null;

  config = configOf host;
  inherit (config) nodes sources definitions;
  fileOf = name: sources.${name};
  isName = n: builtins.match "[a-z][a-z0-9_]*" n != null;

  # Kind, needs, role and parameters are read without module arguments, so they cannot depend on them.
  shapeOf =
    file: raw:
    if isFunction raw then
      raw (
        mapAttrs (
          arg: _:
          throw "${file}: ${arg} is not available while the plan reads kind, needs, role and parameters"
        ) (functionArgs raw)
      )
    else
      raw;

  componentOf =
    name: raw:
    let
      def = shapeOf (fileOf name) raw;
      funcs = lib.genAttrs (filter (fn: def ? ${fn}) names.functions) (
        fn:
        let
          params = attrNames (functionArgs def.${fn});
        in
        {
          inherit params;
          refs = lib.subtractLists names.injected params;
          defaults = filter (p: (functionArgs def.${fn}).${p}) params;
        }
      );
    in
    {
      inherit name def funcs;
      file = fileOf name;
      kind = def.kind or "";
      needs = def.needs or [ ];
      role = def.role or false;
      accept = def.accept or null;
      refs = lib.unique (lib.concatMap (f: f.refs) (lib.attrValues funcs));
    };

  components = mapAttrs componentOf definitions;
  componentNames = attrNames components;

  # What selection needs from compiled props: the calls and the kind and role of each component.
  # Roles plan every host with its own props.
  selectionIn =
    cfg:
    let
      shapes = mapAttrs (name: raw: shapeOf cfg.sources.${name} raw) cfg.definitions;
    in
    rec {
      inherit (cfg) nodes;
      callsOf = key: nodes.${key}.calls;
      isComponentNode = key: nodes.${key}.rule.args == [ ];
      # A rule without parameters is a component whether or not it has a Nix file.
      kindOf = key: shapes.${key}.kind or "";
      isRole = key: (shapes.${key}.role or false) == true;
      declaresMachine = key: kindOf key != "";
    };
  selection = selectionIn config;
  inherit (selection)
    callsOf
    isComponentNode
    kindOf
    declaresMachine
    ;

  closureOf =
    key:
    map (x: x.key) (
      builtins.genericClosure {
        startSet = map (k: { key = k; }) (callsOf key);
        operator = x: map (k: { key = k; }) (callsOf x.key);
      }
    );

  where = key: "${nodes.${key}.location}: ${key}";

  # Only the names below the directories of props are read here. A file is imported only as the
  # definition of the rule that names it, so a file that shares a rule's name but is not named
  # stays unread.
  nixFiles = lib.listToAttrs (map (f: lib.nameValuePair f.file f.type) config.nixFiles);
  # file -> the ground calls whose own clauses name it with unsafe
  namedBy = lib.zipAttrs (
    lib.concatMap (key: map (file: { ${file} = key; }) nodes.${key}.unsafe) (attrNames nodes)
  );
  typeOf =
    file:
    let
      path = config.pathOf file;
    in
    nixFiles.${file} or (if builtins.pathExists path then builtins.readFileType path else "missing");

  fileChecks =
    map (
      key:
      let
        node = nodes.${key};
      in
      checked [
        (fail (!isComponentNode key)
          "${where key}: unsafe names the Nix file of a component, which is a rule without parameters; the file cannot read the arguments of ${node.rule.name}"
        )
        (fail (length node.unsafe > 1)
          "${where key}: names ${concatStringsSep ", " node.unsafe} with unsafe; a component has one Nix file, so give each file its own rule and require those rules"
        )
      ] null
    ) (filter (key: nodes.${key}.unsafe != [ ]) (attrNames nodes))
    ++ map (
      file:
      let
        by = namedBy.${file} or [ ];
        type = typeOf file;
      in
      checked [
        (fail (by != [ ] && type == "missing")
          "${where (head by)} names unsafe(\"${baseNameOf file}\"), but ${file} does not exist; the file lies beside the DSL file of the rule"
        )
        (fail (type != "missing" && type != "regular")
          "${file}: is a ${type}; a component's Nix file must be a regular file beside the DSL file that names it"
        )
        (fail (by == [ ])
          "${file}: no rule names it; add unsafe(\"${baseNameOf file}\") to the rule whose component it implements, in a DSL file beside it, or delete the file"
        )
        (fail (length by > 1)
          "${file}: ${concatStringsSep " and " by} all name it with unsafe; one rule owns a file, so let the others require ${head by}"
        )
      ] null
    ) (lib.unique (attrNames nixFiles ++ attrNames namedBy));

  definitionChecks = lib.concatMap (
    name:
    let
      e = components.${name};
      inherit (e) def file;
      unknown = lib.subtractLists names.attributes (attrNames def);
    in
    [
      (fail (!isAttrs def) "${file}: a component must be an attribute set")
      (fail (unknown != [ ])
        "${file}: attribute \"${head unknown}\" is not allowed (use ${concatStringsSep ", " names.attributes})"
      )
      (fail (
        !(elem e.kind [
          ""
          "machine"
          "machine_fact"
        ])
      ) "${file}: kind must be \"machine\" or \"machine_fact\"")
      (fail (!isList e.needs || !all isString e.needs) "${file}: needs must be a list of component names")
      (fail (e.role != false && e.role != true) "${file}: role must be true")
      (fail (def ? role && e.role == false) "${file}: role must be true")
      (fail (
        declaresMachine name && e.needs != [ ]
      ) "${file}: a component with kind = \"${e.kind}\" describes the machine and takes no needs")
      (fail (declaresMachine name && e.role)
        "${file}: a component with kind = \"${e.kind}\" is true for every user of the host and cannot be a role"
      )
      (fail (def ? accept && !isFunction def.accept) "${file}: accept must be a function")
      (fail (
        def ? accept && !any (fn: e.funcs ? ${fn} && elem "incoming" e.funcs.${fn}.params) names.settings
      ) "${file}: accept requires nixos, home or user_nixos with incoming")
    ]
    ++ map (
      fn:
      let
        info = e.funcs.${fn};
        bad = filter (p: !isName p || elem p names.moduleArgs) info.params;
      in
      checked [
        (fail (!isFunction def.${fn}) "${file}: ${fn} must be a function")
        (fail (info.defaults != [ ]) "${file}: ${fn}: parameters must be plain names")
        (fail (bad != [ ])
          "${file}: ${fn}: parameter \"${head bad}\" is not a component name; module arguments such as pkgs and lib are arguments of the file"
        )
        (fail (
          elem "incoming" info.params && !elem fn names.settings
        ) "${file}: only nixos, home and user_nixos may take incoming")
      ] null
    ) (attrNames e.funcs)
  ) componentNames;

  ruleChecks = lib.concatMap (
    key:
    let
      node = nodes.${key};
      name = node.rule.name;
    in
    [
      (fail (!isName name) "${where key}: rule names must match [a-z][a-z0-9_]*")
      (fail (elem name names.reserved) "${where key}: the name \"${name}\" is reserved")
      (fail (isComponentNode key && node.calls == [ ] && node.facts == [ ] && node.unsafe == [ ])
        "${where key}: empty rule; add clauses, or name the component's Nix file with unsafe(\"<file>.nix\")"
      )
    ]
    ++ map (
      fact:
      fail (
        !(elem (head (lib.splitString "." fact.path)) [
          "nixos"
          "home"
        ])
        || length (lib.splitString "." fact.path) < 2
      ) "${where key}: expected nixos or home prefix on ${fact.path}"
    ) node.facts
    ++ map (
      callee:
      checked [
        (fail (kindOf callee == "machine")
          "${where key}: \"${callee}\" is a machine component; only the machine key of a host file selects it"
        )
        (fail (declaresMachine callee && !declaresMachine key)
          "${where key}: \"${callee}\" describes the machine; only machine components and other machine facts may require it. Name it in needs instead"
        )
      ] null
    ) node.calls
  ) (attrNames nodes);

  # A reference never selects a component. The referenced component must follow from the
  # component's own rule, so it is selected wherever the component is.
  referenceChecks = lib.concatMap (
    name:
    let
      e = components.${name};
      reachable = closureOf name;
    in
    map (
      r:
      fail (!elem r names.virtual && r != name && !elem r reachable) (
        if !(components ? ${r}) && !(nodes ? ${r}) then
          "${e.file}: unknown component \"${r}\""
        else
          "${e.file}: reads or writes ${r}, which the rule for ${name} (${nodes.${name}.location}) does not require; add ${r} to that rule, or move the shared value to a component both rules require"
      )
    ) e.refs
    ++ map (
      n:
      checked [
        (fail (!(components ? ${n})) "${e.file}: unknown component \"${n}\" in needs")
        (fail (kindOf n != "machine_fact")
          "${e.file}: \"${n}\" in needs is not a machine fact; require a component that can be installed from the rule for ${name} (${nodes.${name}.location})"
        )
      ] null
    ) e.needs
  ) componentNames;

  # Host loading runs against the props of the host it loads: selectable, loadHost and derive
  # take the selection of those props.
  selectable =
    sel: file: key:
    if !isString key then
      "${file}: purposes must be a list of component names"
    else if !(sel.nodes ? ${key}) || !sel.isComponentNode key then
      "${file}: unknown component \"${key}\""
    else
      null;

  selectablePurpose =
    sel: file: key: hasMachine:
    if selectable sel file key != null then
      selectable sel file key
    else if sel.kindOf key == "machine" then
      "${file}: \"${key}\" is a machine component; write it as machine = \"${key}\""
    else if sel.declaresMachine key && hasMachine then
      "${file}: \"${key}\" describes the machine; require it from the machine component instead of listing it in purposes"
    else
      null;

  # Components receive users as values; a purpose is a judgment, which components must not read (rule A).
  withoutPurposes = map (u: if isAttrs u then removeAttrs u [ "purposes" ] else u);

  # loadHost returns { error } or { spec }, so roles can leave out a host that does not load.
  loadHost =
    sel: file: values:
    let
      machine = values.machine or null;
      machineError =
        if machine == null then
          null
        else if !isString machine then
          "${file}: machine must be a component name"
        else if selectable sel file machine != null then
          selectable sel file machine
        else if sel.kindOf machine != "machine" then
          "${file}: machine must name a component with kind = \"machine\", but \"${machine}\" has none"
        else
          null;
      hasMachine = machine != null;
      users = values.users or null;
      addUser =
        acc: entry:
        if acc ? error then
          acc
        else if !isAttrs entry then
          { error = "${file}: each entry of users must be an attribute set"; }
        else
          let
            name = entry.name or "";
            purposes = entry.purposes or null;
            purposeError =
              if purposes == null then
                null
              else if !isList purposes then
                "${file}: purposes must be a list of component names"
              else
                lib.findFirst (x: x != null) null (map (p: selectablePurpose sel file p hasMachine) purposes);
          in
          if !isString name then
            { error = "${file}: the name of a user must be a string"; }
          else if purposeError != null then
            { error = purposeError; }
          else if name == "" then
            { error = "${file}: each entry of users needs a name"; }
          else if elem name acc.seen then
            { error = "${file}: user \"${name}\" is listed twice"; }
          else if purposes == null then
            { error = "${file}: user ${name} has no purposes (write purposes = [ ] to select none)"; }
          else
            {
              seen = acc.seen ++ [ name ];
              users = acc.users ++ [
                {
                  inherit name purposes;
                  values = removeAttrs entry [
                    "name"
                    "purposes"
                  ];
                }
              ];
            };
      loaded = foldl' addUser {
        seen = [ ];
        users = [ ];
      } users;
    in
    if !isString (values.system or null) then
      { error = "${file}: system must name the platform, such as \"x86_64-linux\""; }
    else if values ? purposes then
      { error = "${file}: purposes belongs to each entry of users, not to the host"; }
    else if values ? linux then
      { error = "${file}: linux is set by purposes"; }
    else if values ? darwin then
      { error = "${file}: darwin is set by purposes"; }
    else if machineError != null then
      { error = machineError; }
    else if !isList users || users == [ ] then
      { error = "${file}: users must list at least one user"; }
    else if loaded ? error then
      { inherit (loaded) error; }
    else
      {
        spec = {
          machine = if machine == null then "" else machine;
          inherit (loaded) users;
          values = removeAttrs values [ "machine" ] // {
            users = withoutPurposes users;
          };
        };
      };

  axiomsOf =
    spec: u:
    lib.optionalAttrs (spec.machine != "") { ${spec.machine} = "machine"; }
    // lib.genAttrs u.purposes (_: "purposes");

  # Breadth first from every axiom at once, so each call keeps a shortest explanation.
  derive =
    sel: axioms:
    let
      visit =
        acc: frontier:
        if frontier == [ ] then
          acc
        else
          let
            step = foldl' (
              s: parent:
              foldl' (
                s': child:
                if s'.seen ? ${child} then
                  s'
                else
                  {
                    seen = s'.seen // {
                      ${child} = {
                        rule = "requires";
                        from = [ parent ];
                      };
                    };
                    next = s'.next ++ [ child ];
                  }
              ) s (sel.callsOf parent)
            ) acc frontier;
          in
          visit {
            inherit (step) seen;
            next = [ ];
          } step.next;
      roots = attrNames axioms;
    in
    (visit {
      seen = mapAttrs (_: axiom: { inherit axiom; }) axioms;
      next = [ ];
    } roots).seen;

  chain =
    g: key:
    let
      go =
        path: k:
        let
          r = g.${k};
        in
        if r ? axiom then path else go ([ (head r.from) ] ++ path) (head r.from);
    in
    concatStringsSep " → " (go [ key ] key);

  machines.all = mapAttrs (
    _: d:
    removeAttrs d.record [
      "purposes"
      "machine"
    ]
    // lib.optionalAttrs (isList (d.record.users or null)) { users = withoutPurposes d.record.users; }
  ) declarations;

  # One selection per compiled props, shared by the hosts that list the same DSL files.
  selections = listToAttrs (
    map (name: lib.nameValuePair (configOf name).key (selectionIn (configOf name))) (
      attrNames declarations
    )
  );

  # roles.hosts.<host>.<user>: the role components true for the user. Selection reads no value
  # (rule A), so every host is planned before any component runs.
  roles.hosts = lib.filterAttrs (_: users: users != { }) (
    mapAttrs (
      name: d:
      let
        sel = selections.${(configOf name).key};
        loaded = loadHost sel d.file d.record;
      in
      if loaded ? error then
        { }
      else
        lib.filterAttrs (_: roleNames: roleNames != [ ]) (
          listToAttrs (
            map (u: {
              inherit (u) name;
              value = filter sel.isRole (attrNames (derive sel (axiomsOf loaded.spec u)));
            }) loaded.spec.users
          )
        )
    ) declarations
  );

  target = declarations.${host} or (throw "host ${host}: no host file declares it");
  loadedHost = loadHost selection target.file target.record;
  spec = if loadedHost ? error then throw loadedHost.error else loadedHost.spec;
  inherit (spec.values) system;
  isDarwin = lib.hasSuffix "-darwin" system;

  hostValues = {
    linux = lib.hasSuffix "-linux" system;
    darwin = isDarwin;
  }
  // spec.values;

  # The public values of user, and of a component whose public reads one, differ per user.
  publicParams =
    name:
    if components ? ${name} && components.${name}.funcs ? public then
      components.${name}.funcs.public.refs
    else
      [ ];
  publicClosure =
    starts:
    map (x: x.key) (
      builtins.genericClosure {
        startSet = map (key: { inherit key; }) starts;
        operator = x: map (key: { inherit key; }) (publicParams x.key);
      }
    );
  perUser = lib.genAttrs componentNames (name: elem "user" (publicClosure [ name ])) // {
    user = true;
  };
  readsPerUser = f: any (p: perUser.${p} or false) f.refs;

  publicChecks = map (
    name:
    fail (elem name (publicClosure (publicParams name))) "${fileOf name}: public values read each other in a cycle"
  ) componentNames;

  # Rule B: NixOS settings are the same whichever user's selection brought the component in.
  ruleBChecks = map (
    name:
    let
      e = components.${name};
    in
    fail (e.funcs ? nixos && readsPerUser e.funcs.nixos)
      "${e.file}: nixos reads a value that differs per user (user, or a component whose public reads it); move the per-user part to home or user_nixos"
  ) componentNames;

  requirementsOf =
    class: keys:
    lib.concatMap (
      key:
      map (fact: fact // { path = lib.tail (lib.splitString "." fact.path); }) (
        filter (fact: lib.hasPrefix "${class}." fact.path) nodes.${key}.facts
      )
    ) (sortStrings keys);

  users = listToAttrs (
    map (
      u:
      let
        reasons = derive selection (axiomsOf spec u);
        selected = sortStrings (attrNames reasons);
        selectedComponents = filter (k: components ? ${k}) selected;
        needsChecks = map (
          name:
          let
            missing = filter (n: !(reasons ? ${n})) components.${name}.needs;
          in
          fail (missing != [ ])
            "${fileOf name}: ${name} is true for user ${u.name} on host ${host} (${chain reasons name}) but needs ${concatStringsSep ", " missing}, which is not true for the user; choose this on a machine whose machine component requires them"
        ) selectedComponents;
        values =
          if u.values ? home then
            throw "host ${host}: user ${u.name}: home is set by purposes"
          else
            {
              inherit (u) name;
              home = (if isDarwin then "/Users/" else "/home/") + u.name;
            }
            // u.values;
      in
      {
        inherit (u) name;
        value = checked needsChecks {
          inherit reasons selected values;
          purposes = sortStrings u.purposes;
          components = selectedComponents;
          requirements.home = requirementsOf "home" selected;
        };
      }
    ) spec.users
  );

  hostSelected = sortStrings (lib.unique (lib.concatMap (u: u.selected) (lib.attrValues users)));
in
# The other checks import the files while Nix builds their list, so the file references are
# checked first.
builtins.seq (checked fileChecks null) (
  checked
    (
      definitionChecks
      ++ ruleChecks
      ++ referenceChecks
      ++ publicChecks
      ++ ruleBChecks
      ++ [
        spec
        hostValues
      ]
    )
    {
      inherit
        host
        system
        users
        perUser
        ;
      inherit (spec) machine;
      # User names in file order; the NixOS module merges per-user settings in this order.
      userOrder = map (u: u.name) spec.users;
      # component -> function -> parameter names, which the modules fill.
      parameters = mapAttrs (_: e: mapAttrs (_: f: f.params) e.funcs) components;
      kinds = mapAttrs (_: e: e.kind) components;
      components = filter (k: components ? ${k}) hostSelected;
      selected = hostSelected;
      requirements.nixos = requirementsOf "nixos" hostSelected;
      shared = {
        host = hostValues;
        inherit machines owner roles;
      };
    }
)
