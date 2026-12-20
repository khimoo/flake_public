# The value each host gives the listed options, and where they are declared.
# optionsFile holds { host = [ { display; parts; } ]; }, with parts as a concrete path of the host.
{
  flakeRef,
  optionsFile,
}:
let
  flake = builtins.getFlake flakeRef;
  inherit (flake.inputs.nixpkgs) lib;
  wanted = builtins.fromJSON (builtins.readFile optionsFile);
  show = import ./show.nix lib { };

  # An element can write below an option, such as programs.git.settings.init.defaultBranch inside
  # the programs.git.settings option, so the declaration is that of the longest prefix that is an option.
  declaration =
    opts: path:
    let
      prefixes = lib.reverseList (lib.genList (n: lib.take (n + 1) path) (builtins.length path));
      found = lib.findFirst (p: lib.isOption (lib.attrByPath p null opts)) null prefixes;
    in
    if found == null then
      null
    else
      map (d: {
        file = builtins.unsafeDiscardStringContext (toString d.file);
        inherit (d) line;
      }) ((lib.attrByPath found null opts).declarationPositions or [ ]);

  finalForHost =
    host: options:
    let
      locate = import ./evaluated.nix { inherit flake host; };
    in
    builtins.listToAttrs (
      map (
        o:
        let
          inherit (locate o.parts) configuration path;
        in
        assert path != [ ];
        lib.nameValuePair o.display (
          if configuration == null then
            {
              value."$missing" = true;
              positions = null;
            }
          else
            {
              value = show (lib.attrByPath path { "$missing" = true; } configuration.config);
              positions = declaration configuration.options path;
            }
        )
      ) options
    );
in
lib.mapAttrs finalForHost wanted
