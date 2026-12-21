# Exports what the purposes CLI reads, as JSON-safe data.
# Compiles the shared DSL once using the current system's purposes compiler, then projects each
# host's and user's reachable calls, concrete option paths and unsafe blocks.
#
# For the hosts named in settingsOf, each unsafe block also has the settings its module defines there.
{
  repo,
  settingsOf ? [ ],
}:
let
  root = /. + repo;
  flake = builtins.getFlake repo;
  inherit (flake) inputs;
  inherit (inputs.nixpkgs) lib;
  pkgs = inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
  configurations = import (root + "/lib/configurations.nix") { inherit inputs; };
  inherit (configurations) declarations relative from assets;
  purposesLib = inputs.purposes.lib.forSystem builtins.currentSystem;
  compiler = purposesLib.compiler;
  sources = import (inputs.purposes + "/nix/sources.nix") {
    inherit lib pkgs;
    from = from ++ assets;
    stage = "${compiler}/libexec/stage";
  };
  output = pkgs.runCommand "purposes-diagnostics.json" { } ''
    ${compiler}/bin/purposes ${lib.escapeShellArgs sources.arguments} > "$out"
  '';
  report = builtins.fromJSON (builtins.readFile output);
  show = import ./show.nix lib {
    maxDepth = 64;
    maxAttrs = 100000;
  };

  scopes = {
    nixos = {
      arity = 1;
      root = _: [ ];
    };
    home = {
      arity = 2;
      root = args: [
        "home-manager"
        "users"
        (builtins.elemAt args 1)
      ];
    };
    account = {
      arity = 2;
      root = args: [
        "users"
        "users"
        (builtins.elemAt args 1)
      ];
    };
  };

  placeSetting =
    s:
    let
      segments = lib.splitString "." s.option;
      scope = scopes.${builtins.head segments};
    in
    {
      machine = builtins.head s.args;
      path = scope.root s.args ++ builtins.tail segments;
      inherit (s) op value;
    };

  placeBlock =
    b:
    let
      located = sources.locate b;
      scope = scopes.${b.scope};
    in
    located
    // {
      machine = builtins.head b.args;
      path = scope.root b.args;
      args = lib.drop scope.arity b.args;
    };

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

  at = l: "${relative (sources.locate l).file}:${toString l.line}:${toString l.column}";

  # Settings as { path; value; } rows: attribute paths down to the values, through mkIf, mkMerge and
  # priorities.
  rows =
    prefix: v:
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

  allBlocks = lib.concatMap (n: map placeBlock n.direct.unsafe) report.nodes;
  loadBlock = sources.modules allBlocks;

  applyArgs =
    block:
    lib.foldl' (fn: val: fn val) (loadBlock block) block.args;

  # Group nodes by (host, user) where user is null for machine-level calls.
  nodesByHost =
    hostName: d:
    let
      locate = import ./evaluated.nix {
        inherit flake;
        host = hostName;
      };
      userNames = map (u: u.name) d.record.users;
      ownerOf =
        call:
        if call.args == [ ] || builtins.head call.args != hostName then
          null
        else if builtins.length call.args >= 2 && builtins.elem (builtins.elemAt call.args 1) userNames then
          { user = builtins.elemAt call.args 1; }
        else
          { user = null; };

      rootTexts = map callText report.roots;

      buildSelection =
        user:
        let
          matches =
            n:
            let
              o = ownerOf n.call;
            in
            o != null && o.user == user;
          matchingNodes = builtins.filter matches report.nodes;
          purposes = builtins.filter (t: builtins.elem t rootTexts) (map (n: callText n.call) matchingNodes);
          elements = lib.listToAttrs (
            map (
              n:
              let
                localSettings = builtins.filter (s: s.machine == hostName) (
                  map placeSetting n.direct.settings
                );
                localBlocks = builtins.filter (b: b.machine == hostName) (
                  map placeBlock n.direct.unsafe
                );
                localRequires = builtins.filter (c: (ownerOf c) != null && (ownerOf c).user == user) n.calls;
              in
              lib.nameValuePair (callText n.call) {
                location = at n.location;
                requires = map callText localRequires;
                facts = map (s: {
                  inherit (s) op path value;
                }) localSettings;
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
                    arguments = builtins.length b.args;
                  }
                  // lib.optionalAttrs (builtins.elem hostName settingsOf) (
                    settingsOrReason locate b.path (applyArgs b)
                  )
                ) localBlocks;
              }
            ) matchingNodes
          );
        in
        {
          inherit user purposes elements;
        };
    in
    {
      file = "hosts/purposes.dsl";
      inherit (d.record) system;
      selections = [ (buildSelection null) ] ++ map (u: buildSelection u.name) d.record.users;
    };
in
lib.mapAttrs (name: d: show (nodesByHost name d)) declarations
