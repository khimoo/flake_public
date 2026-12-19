{
  flakeRef,
  optionsFile,
}:
let
  flake = builtins.getFlake flakeRef;
  inherit (flake.inputs.nixpkgs) lib;
  wanted = builtins.fromJSON (builtins.readFile optionsFile);

  show = import ./show.nix lib { };

  missing = {
    "$missing" = true;
  };
  values =
    root: pairs:
    builtins.listToAttrs (
      map (
        p:
        assert p.parts != [ ];
        lib.nameValuePair p.display (show (lib.attrByPath p.parts missing root))
      ) pairs
    );

  # An element can write below an option, such as programs.git.settings.init.defaultBranch inside
  # the programs.git.settings option, so the declaration is that of the longest prefix that is an option.
  declaration =
    opts: parts:
    let
      prefixes = lib.reverseList (lib.genList (n: lib.take (n + 1) parts) (builtins.length parts));
      found = lib.findFirst (p: lib.isOption (lib.attrByPath p null opts)) null prefixes;
    in
    if found == null then
      null
    else
      {
        option = lib.concatStringsSep "." found;
        positions = map (d: {
          file = builtins.unsafeDiscardStringContext (toString d.file);
          inherit (d) line;
        }) ((lib.attrByPath found null opts).declarationPositions or [ ]);
      };
  declarations =
    opts: pairs:
    builtins.listToAttrs (map (p: lib.nameValuePair p.display (declaration opts p.parts)) pairs);
  finalForHost =
    host: want:
    if !(flake.nixosConfigurations ? ${host}) then
      throw "Unknown NixOS host: ${host}"
    else
      let
        inherit (flake.nixosConfigurations.${host}) config options;
        homeUsers = config.home-manager.users or { };
      in
      {
        nixos = values config want.nixos;
        users = lib.mapAttrs (
          user: pairs: if homeUsers ? ${user} then values homeUsers.${user} pairs else null
        ) want.users;
        declarations = {
          nixos = declarations options want.nixos;
          users = lib.mapAttrs (
            user: pairs:
            if homeUsers ? ${user} then
              declarations options.home-manager.users.valueMeta.attrs.${user}.configuration.options pairs
            else
              null
          ) want.users;
        };
      };
in
lib.mapAttrs finalForHost wanted
