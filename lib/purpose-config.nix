# The framework the host files use. hosts/<host>/default.nix returns framework.host { props; ... },
# a host declaration. Planning reads every declaration, because components read the values of all
# hosts (machines) and the roles each user holds on any host (roles).
#
# Each host compiles its props: the DSL files that lib.sources of the purposes flake lists, read
# as one namespace by tools/purpose-plan. A file is named by its path relative to root, so two
# files with one name in different directories stay apart.
{
  # The package set that builds the planner. An evaluation without a store passes { lib } and planned.
  pkgs,
  # The source of the purposes flake: its Haskell library and its Nix library.
  purposeSrc,
  # Files are named relative to root in messages and module keys.
  root,
  # host name -> the file that declares the host.
  hostFiles,
  # The repository owner's values, which components read as owner.
  owner,
  # props key -> a JSON file of the nodes another evaluation planned (its planned output), so an
  # evaluation without a store, or of a copy of root, skips the planner.
  planned ? { },
}:
let
  inherit (pkgs) lib;
  upstream = import "${purposeSrc}/nix" { inherit lib; };

  relative =
    path:
    let
      s = toString path;
    in
    if s == toString root then "." else lib.removePrefix "${toString root}/" s;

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

  declarations = builtins.mapAttrs (
    name: file:
    let
      declared = import file { inherit framework; };
    in
    if !(builtins.isAttrs declared && declared ? record && declared ? props) then
      throw "${relative file}: a host file returns framework.host { props = [ ... ]; ... }"
    else
      declared // { file = relative file; }
  ) hostFiles;

  # One graph per set of DSL files, shared by the hosts that list the same files. The key names
  # them relative to root, so an evaluation of a copy of root finds the nodes planned for it.
  keyOf = props: lib.concatMapStringsSep "\n" relative (upstream.sources props);
  configs = builtins.listToAttrs (
    map (
      declaration:
      let
        key = keyOf declaration.props;
      in
      lib.nameValuePair key (compile key declaration.props)
    ) (builtins.attrValues declarations)
  );
  configOf = name: configs.${keyOf declarations.${name}.props};

  planner = pkgs.runCommand "purpose-plan" { nativeBuildInputs = [ pkgs.ghc ]; } ''
    mkdir -p "$out/bin"
    ghc --make -Wall -Werror -i${purposeSrc}/src -outputdir build ${../tools/purpose-plan/Main.hs} -o "$out/bin/purpose-plan"
  '';

  compile =
    key: props:
    let
      dslFiles = upstream.sources props;
      # The planner names files by their paths, which differ between copies of root.
      graph = pkgs.runCommand "purposes-graph.ndjson" { } ''
        ${planner}/bin/purpose-plan ${lib.escapeShellArgs (upstream.sourceArguments dslFiles)} > "$out"
      '';
      locate = l: "${relative l.file}:${toString l.line}:${toString l.column}";
      nodes =
        if planned ? ${key} then
          builtins.fromJSON (builtins.readFile planned.${key})
        else
          builtins.listToAttrs (
            map (
              line:
              let
                node = builtins.fromJSON line;
              in
              lib.nameValuePair node.call (
                node
                // {
                  location = locate node.location;
                  unsafe = map relative node.unsafe;
                }
              )
            ) (builtins.filter (line: line != "") (lib.splitString "\n" (builtins.readFile graph)))
          );
      # The report names an unsafe file by the directory of its DSL file and its name.
      directories = builtins.listToAttrs (
        map (file: lib.nameValuePair (relative (dirOf file)) (dirOf file)) dslFiles
      );
      pathOf = file: directories.${dirOf file} + "/${baseNameOf file}";
      # The Nix files below the directories of props, which only the rules may name. A DSL file
      # given on its own brings only the files its rules name.
      walk =
        directory:
        lib.concatMap (
          entry:
          let
            path = directory + "/${entry.name}";
          in
          if lib.hasPrefix "." entry.name then
            [ ]
          else if entry.value == "directory" then
            walk path
          else if lib.hasSuffix ".nix" entry.name then
            [
              {
                file = relative path;
                type = entry.value;
              }
            ]
          else
            [ ]
        ) (lib.attrsToList (builtins.readDir directory));
      # A component's Nix file is the one file its own rule names with unsafe("<file>.nix").
      sources = lib.mapAttrs (_: node: builtins.head node.unsafe) (
        lib.filterAttrs (_: node: node.rule.args == [ ] && node.unsafe != [ ]) nodes
      );
    in
    {
      inherit
        key
        nodes
        sources
        pathOf
        ;
      dslFiles = map relative dslFiles;
      nixFiles = lib.concatMap (
        path: lib.optionals (builtins.readFileType path == "directory") (walk path)
      ) props;
      definitions = lib.mapAttrs (_: file: import (pathOf file)) sources;
    };

  planHost =
    host:
    import ./plan-host.nix {
      inherit
        lib
        host
        declarations
        configOf
        owner
        ;
    };
  modules =
    host:
    import ./element-modules.nix {
      inherit lib;
      plan = planHost host;
      config = configOf host;
      inherit (upstream) moduleFor;
    };
in
{
  inherit
    framework
    declarations
    configOf
    planner
    planHost
    modules
    ;
  planned = builtins.mapAttrs (
    _: config: pkgs.writeText "purposes-nodes.json" (builtins.toJSON config.nodes)
  ) configs;
}
