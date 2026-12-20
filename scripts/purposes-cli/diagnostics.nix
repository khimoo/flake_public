# Exports what the purposes CLI reads, as JSON-safe data. Per host: its declaration file, its system and its
# selections, the host's own (user = null) before those of its users. A selection has its purposes and the
# calls its plan selects. A call has where its rule is written, the calls it requires, its facts and its
# unsafe blocks. One call can differ between selections, which give the @ variables their values, so nothing
# here is shared between them.
#
# For the hosts named in settingsOf, each unsafe block also has the settings its module defines there. They
# come from calling the plan's module with the module arguments of the evaluated host, so the diagnostics
# keep no copy of the configuration. The plans are compiled with the package set of this machine, so no
# host's system needs a builder.
{
  repo,
  settingsOf ? [ ],
}:
let
  root = /. + repo;
  flake = builtins.getFlake repo;
  inherit (flake) inputs;
  inherit (inputs.nixpkgs) lib;
  configurations = import (root + "/lib/configurations.nix") { inherit inputs; };
  inherit (configurations) declarations relative;
  compiled = configurations.plansWith builtins.currentSystem;
  show = import ./show.nix lib {
    maxDepth = 64;
    maxAttrs = 100000;
  };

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
  at = l: "${relative l.file}:${toString l.line}:${toString l.column}";

  # Settings as { path; value; } rows: attribute paths down to the values, through mkIf, mkMerge and
  # priorities.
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

  argsOf =
    configuration:
    let
      args = configuration._module.args or { };
      specialArgs = configuration._module.specialArgs or { };
    in
    {
      inherit lib;
    }
    // args
    // specialArgs
    // {
      inherit (configuration) config options;
    };

  unread = reason: {
    settings = [ ];
    inherit reason;
  };
  # What a module value defines at its destination, or the reason why that cannot be read. Calling a module
  # without an argument it requires is an error that Nix cannot catch, so the arguments are checked first.
  settings =
    locate: destination: module:
    let
      inherit (locate destination) configuration;
      f = if builtins.isPath module || builtins.isString module then import module else module;
      available = argsOf configuration;
      wanted = lib.functionArgs f;
      missing = builtins.filter (a: !wanted.${a} && !(available ? ${a})) (builtins.attrNames wanted);
      m =
        if !lib.isFunction f then
          f
        else if wanted == { } then
          f available
        else
          f (builtins.intersectAttrs wanted available);
      body =
        if m ? config || m ? options then
          m.config or { }
        else
          removeAttrs m [
            "imports"
            "_file"
            "_class"
            "key"
          ];
    in
    if configuration == null then
      unread "the host has no configuration there"
    else if lib.isFunction f && missing != [ ] then
      unread "the module needs the argument ${lib.concatStringsSep ", " missing}"
    else if !builtins.isAttrs m then
      unread "the module is a ${builtins.typeOf m}"
    else
      let
        found = builtins.filter (r: r.path != [ ]) (rows [ ] body);
        inUsers =
          r:
          destination == [ ]
          &&
            lib.take 2 r.path == [
              "home-manager"
              "users"
            ];
        # A whole home as one value is a module of its own, not an option with a final value.
        homes = map (r: r // settingsOrReason locate r.path r.value) (
          builtins.filter (r: inUsers r && builtins.length r.path == 3) found
        );
        reasons = builtins.filter (r: r != null) (map (h: h.reason) homes);
      in
      {
        settings =
          builtins.filter (r: !(inUsers r && builtins.length r.path <= 3)) found
          ++ lib.concatMap (h: map (r: r // { path = h.path ++ r.path; }) h.settings) homes;
        reason = if reasons == [ ] then null else lib.concatStringsSep "; " (lib.unique reasons);
      };

  settingsOrReason =
    locate: destination: module:
    let
      s = settings locate destination module;
      tried = builtins.tryEval (builtins.deepSeq (map (r: r.path) s.settings) s);
    in
    if tried.success then tried.value else unread "evaluating the module failed";

  # plan.unsafe repeats the blocks of the calls and adds their modules, already applied to the arguments of
  # the block. One call of a rule can differ from another only in these arguments, so they are part of the key.
  blockKey =
    b:
    builtins.unsafeDiscardStringContext (
      builtins.toJSON [
        (toString b.file)
        b.line
        b.column
        b.path
        b.args
        b.code
      ]
    );

  selection =
    host: user: purposes: plan:
    let
      locate = import ./evaluated.nix { inherit flake host; };
      modules = lib.listToAttrs (map (b: lib.nameValuePair (blockKey b) b.module) plan.unsafe);
    in
    {
      inherit user purposes;
      elements = lib.listToAttrs (
        map (
          n:
          lib.nameValuePair (callText n.call) {
            location = at n.location;
            requires = map callText n.calls;
            facts = map (f: {
              inherit (f) op value;
              path = f.segments;
            }) n.direct.facts;
            unsafe = map (
              b:
              {
                file = relative b.file;
                inherit (b)
                  line
                  column
                  path
                  code
                  ;
                # Only the number: an argument can be a value that the output should not repeat.
                arguments = builtins.length b.args;
              }
              // lib.optionalAttrs (builtins.elem host settingsOf) (
                settingsOrReason locate b.path modules.${blockKey b}
              )
            ) n.direct.unsafe;
          }
        ) plan.report.nodes
      );
    };
in
lib.mapAttrs (
  name: d:
  let
    host = {
      inherit (d) file;
      inherit (d.record) system;
      selections = [
        (selection name null d.record.purposes compiled.${name}.host)
      ]
      ++ map (u: selection name u.name u.purposes compiled.${name}.users.${u.name}) d.record.users;
    };
  in
  # Forcing the plans first lets their rejection reach the user instead of becoming { $error }.
  builtins.deepSeq (map (s: builtins.attrNames s.elements) host.selections) (show host)
) declarations
