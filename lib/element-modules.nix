# Turns a static plan (plan-host.nix) into a NixOS module and one Home Manager module per user.
# A component's functions run inside the module their settings go to, with that module's
# config, lib, pkgs and inputs as the arguments of the component's file.
# config: the compiled props of the host (purpose-config.nix): nodes, sources and definitions.
{
  lib,
  plan,
  config,
  moduleFor,
}:
let
  inherit (builtins)
    attrNames
    concatStringsSep
    elem
    filter
    functionArgs
    head
    isAttrs
    isFunction
    isList
    isString
    seq
    ;
  names = import ./purpose-names.nix;
  inherit (config) nodes sources definitions;
  fileOf = name: sources.${name};

  # The arguments a file declares, taken from the module it runs in, as callPackage does.
  load =
    name: available:
    let
      raw = definitions.${name};
      wanted = functionArgs raw;
      missing = filter (a: !wanted.${a} && !(available ? ${a})) (attrNames wanted);
    in
    if !isFunction raw then
      raw
    else if missing != [ ] then
      throw "${fileOf name}: takes ${head missing}, which is not one of ${concatStringsSep ", " names.moduleArgs}"
    else
      raw (builtins.intersectAttrs wanted available);

  # public, writes and accept hand values to other components, whose modules may differ from
  # the one they run in, so they cannot read the merged configuration.
  valueArgs =
    available:
    available
    // {
      config = throw "public, writes and accept cannot read config: their values reach other modules";
    };

  requirementsOf =
    name:
    lib.foldl' lib.recursiveUpdate { } (
      map (fact: lib.setAttrByPath (lib.splitString "." fact.path) fact.value) (
        filter (fact: fact.op == "set") nodes.${name}.leaves
      )
    );

  has = name: fn: plan.parameters ? ${name} && plan.parameters.${name} ? ${fn};
  paramsOf = name: fn: plan.parameters.${name}.${fn};

  sortBySource = lib.sort (a: b: a.source < b.source);

  # Everything one module needs: the values of components and the writes between them.
  # user is null in the host's NixOS settings.
  environment =
    available: user:
    let
      values = name: load name (valueArgs available);
      # Rule B: settings depend on the component's inputs, not on merged option values. config
      # carries only config.lib, the helpers the module system defines (mkOutOfStoreSymlink).
      settings = name: load name (available // { config = { inherit (available.config) lib; }; });
      userPlan = plan.users.${user};

      argsFor =
        name: fn: refs: incoming:
        lib.genAttrs (paramsOf name fn) (
          p:
          if p == "incoming" then
            incoming
          else if p == "requirements" then
            requirementsOf name
          else
            refs.${p} or (throw "${fileOf name}: ${fn}: ${p} differs per user and is not available to nixos")
        );
      call =
        name: fn: def: args:
        builtins.addErrorContext "while evaluating ${fn} of ${fileOf name}" (def.${fn} args);

      publicIn =
        refs: name:
        let
          v = call name "public" (values name) (argsFor name "public" refs null);
        in
        if !has name "public" then
          { }
        else if isAttrs v then
          v
        else
          throw "${fileOf name}: public must return an attribute set";

      hostRefs = plan.shared // lib.genAttrs (attrNames definitions) (publicIn hostRefs);
      userRefs =
        plan.shared
        // {
          user = userPlan.values;
        }
        // lib.genAttrs (attrNames definitions) (
          name: if plan.perUser.${name} then publicIn userRefs name else hostRefs.${name}
        );

      takesIncoming = name: fns: lib.any (fn: has name fn && elem "incoming" (paramsOf name fn)) fns;

      toWrite =
        name: perUser: w:
        let
          t = w.target;
          extra = lib.subtractLists [
            "target"
            "value"
            "kwargs"
          ] (attrNames w);
          accept = if definitions ? ${t} then (values t).accept or null else null;
          applied =
            let
              formals = functionArgs accept;
              unknown = lib.subtractLists (attrNames formals) (attrNames w.kwargs);
              missing = filter (p: !formals.${p} && !(w.kwargs ? ${p})) (attrNames formals);
            in
            if !isAttrs w.kwargs then
              throw "${fileOf name}: write to ${t}: kwargs must be an attribute set"
            else if unknown != [ ] then
              throw "${fileOf name}: write to ${t}: unexpected keyword ${head unknown}"
            else if missing != [ ] then
              throw "${fileOf name}: write to ${t}: missing keyword ${head missing}"
            else
              builtins.addErrorContext "while applying accept of ${t} to a write from ${name}" (accept w.kwargs);
        in
        if !isAttrs w || !isString (w.target or null) then
          throw "${fileOf name}: writes must return a list of { target; value; } or { target; kwargs; }"
        else if extra != [ ] || (w ? value) == (w ? kwargs) then
          throw "${fileOf name}: a write takes { target; value; } or { target; kwargs; }"
        else if elem t names.injected || !(elem t (paramsOf name "writes")) then
          throw "${fileOf name}: wrote to \"${t}\", which is not a parameter of writes"
        else if accept != null && !(w ? kwargs) then
          throw "${fileOf name}: ${t} has accept; write { target = \"${t}\"; kwargs = { ... }; }"
        else if accept == null && w ? kwargs then
          throw "${fileOf name}: ${t} has no accept; write { target = \"${t}\"; value = ...; }"
        else if
          !takesIncoming t (
            if perUser then
              [
                "home"
                "user_nixos"
              ]
            else
              names.settings
          )
        then
          throw "${fileOf name}: writes to ${t}, which takes no incoming${lib.optionalString perUser " in home or user_nixos, and these writes differ per user"}"
        else
          {
            source = name;
            target = t;
            value = if w ? kwargs then applied else w.value;
          };

      writesIn =
        refs: perUser: name:
        let
          ws = call name "writes" (values name) (argsFor name "writes" refs null);
        in
        if !isList ws then
          throw "${fileOf name}: writes must return a list"
        else
          map (toWrite name perUser) ws;

      writers =
        selected: perUser:
        filter (
          name:
          has name "writes"
          &&
            lib.any (p: plan.perUser.${p} or false) (lib.subtractLists names.injected (paramsOf name "writes"))
            == perUser
        ) selected;
      hostWrites = lib.concatMap (writesIn hostRefs false) (writers plan.components false);
      userWrites =
        if user == null then
          [ ]
        else
          lib.concatMap (writesIn userRefs true) (writers userPlan.components true);

      incomingFor =
        name:
        map (w: { inherit (w) source value; }) (
          sortBySource (
            filter (w: w.target == name && (user == null || lib.elem w.source userPlan.selected)) (
              hostWrites ++ userWrites
            )
          )
        );

      wroteAny = name: lib.any (w: w.source == name) (if user == null then hostWrites else userWrites);

      # Rule A: a component that enters must add something, or the condition belongs in its rule.
      settingsOf =
        name: fn:
        let
          m = call name fn (settings name) (
            argsFor name fn (if user == null then hostRefs else userRefs) (incomingFor name)
          );
        in
        if !isAttrs m then
          throw "${fileOf name}: ${fn} must return an attribute set of settings"
        else if m == { } && !wroteAny name then
          throw "${fileOf name}: ${fn} produced no settings on host ${plan.host}${
            lib.optionalString (user != null) " for user ${user}"
          }; a component that enters must add something (rule A). Put the condition in its rule (${nodes.${name}.location}) or needs instead of returning nothing"
        else
          m;

      # Writes are checked, and accept applied, even when no settings read them.
      checkWrites = builtins.foldl' (acc: w: seq w.value acc) true (hostWrites ++ userWrites);
    in
    {
      inherit settingsOf checkWrites publicIn;
      refs = if user == null then hostRefs else userRefs;
    };

  settingsModule =
    fn: user: name:
    {
      config,
      lib,
      pkgs,
      inputs,
      ...
    }:
    (environment {
      inherit
        config
        lib
        pkgs
        inputs
        ;
    } user).settingsOf
      name
      fn;

  # One module per Nix evaluation scope for the requirements of the rules, so that each option
  # gets one definition from them.
  requirementsModule =
    facts:
    lib.optional (facts != [ ]) {
      _file = "purposes requirements";
      imports = [ (moduleFor facts) ];
    };

  writesModule =
    users: selected:
    lib.optional (lib.any (name: has name "writes") selected) (
      {
        config,
        lib,
        pkgs,
        inputs,
        ...
      }:
      {
        assertions = [
          {
            assertion = builtins.all (
              user:
              (environment {
                inherit
                  config
                  lib
                  pkgs
                  inputs
                  ;
              } user).checkWrites
            ) users;
            message = "purposes: writes";
          }
        ];
      }
    );

  usersWith =
    name: filter (u: elem name plan.users.${u}.components && has name "user_nixos") plan.userOrder;

  # Each component's settings for one scope sit under one module that names the component's file.
  # The key is the file, which one rule owns (plan-host.nix), so a scope imports each file once.
  # The NixOS module holds its nixos settings and the user_nixos settings of each user.
  nixosOf = name: {
    key = "purposes:nixos:${fileOf name}";
    _file = fileOf name;
    imports =
      lib.optional (has name "nixos") (settingsModule "nixos" null name)
      ++ map (u: settingsModule "user_nixos" u name) (usersWith name);
  };

  homeOf = user: name: {
    key = "purposes:home:${user}:${fileOf name}";
    _file = fileOf name;
    imports = [ (settingsModule "home" user name) ];
  };
in
{
  nixos = {
    imports =
      map nixosOf (filter (name: has name "nixos" || usersWith name != [ ]) plan.components)
      ++ requirementsModule plan.requirements.nixos
      ++ writesModule ([ null ] ++ plan.userOrder) plan.components;
  };
  homes = lib.genAttrs plan.userOrder (
    user:
    let
      selected = plan.users.${user}.components;
    in
    {
      imports =
        map (homeOf user) (filter (name: has name "home") selected)
        ++ requirementsModule plan.users.${user}.requirements.home
        ++ writesModule [ user ] selected;
    }
  );

  # What each component's functions return, for the diagnostics. They take the arguments of
  # an evaluated configuration, so the diagnostics see the settings the modules applied.
  outputs = {
    nixos =
      available:
      lib.genAttrs (filter (name: has name "nixos" || usersWith name != [ ]) plan.components) (
        name:
        lib.optionalAttrs (has name "nixos") {
          host = (environment available null).settingsOf name "nixos";
        }
        // lib.optionalAttrs (usersWith name != [ ]) {
          users = lib.genAttrs (usersWith name) (u: (environment available u).settingsOf name "user_nixos");
        }
      );
    homes = lib.genAttrs plan.userOrder (
      user: available:
      lib.genAttrs (filter (name: has name "home") plan.users.${user}.components) (
        name: (environment available user).settingsOf name "home"
      )
    );
  };

  # Runs every function of every component that enters, as far as a module evaluation must
  # before it reads any setting: public values, writes and the shape of each component's settings.
  # Tests use it to see a rejection without evaluating a whole system.
  check =
    available:
    let
      scope =
        user: names: fns:
        let
          env = environment available user;
        in
        builtins.foldl' (acc: x: seq x acc) env.checkWrites (
          # In the host's scope only the public values that are the same for every user exist.
          map (name: seq (env.refs.${name}) null) (filter (name: user != null || !plan.perUser.${name}) names)
          ++ lib.concatMap (name: map (fn: env.settingsOf name fn) (filter (has name) fns)) names
        );
    in
    builtins.foldl' (acc: x: seq x acc) true (
      [ (scope null plan.components [ "nixos" ]) ]
      ++ map (
        user:
        scope user plan.users.${user}.components [
          "home"
          "user_nixos"
        ]
      ) plan.userOrder
    );
}
