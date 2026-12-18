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
  # Each directory of hosts/ with a default.nix declares the host of its name.
  hostFiles =
    lib.mapAttrs (name: _: ../hosts + "/${name}/default.nix") (
      lib.filterAttrs (name: type: type == "directory" && builtins.pathExists (../hosts + "/${name}/default.nix")) (
        builtins.readDir ../hosts
      )
    )
    // extraHosts;
  # pkgs builds the planner of the props; a host plans with the package set of its own system.
  purposesFor =
    pkgs:
    import ./purpose-config.nix {
      inherit pkgs hostFiles owner;
      purposeSrc = inputs.purposes;
      root = ../.;
    };
  # Reading the declarations builds nothing, so it needs no package set.
  inherit (purposesFor { inherit lib; }) declarations;
  hosts = lib.mapAttrs (_: d: d.record) declarations;
  purposesOn = lib.genAttrs (lib.unique (map (h: h.system) (builtins.attrValues hosts))) (
    system: purposesFor nixpkgs.legacyPackages.${system}
  );
  generated = name: purposesOn.${hosts.${name}.system}.modules name;
in
rec {
  inherit
    overlays
    hosts
    hostFiles
    declarations
    purposesFor
    purposesOn
    ;

  mkSystem =
    {
      hostname,
      modules ? [ ],
    }:
    let
      host = hosts.${hostname};
      inherit (host) system users;
      purposes = generated hostname;
    in
    assert lib.assertMsg (users != [ ]) "mkSystem: users must not be empty";
    assert lib.assertMsg (
      builtins.length (lib.unique (map (u: u.name) users)) == builtins.length users
    ) "mkSystem: duplicate username";
    nixpkgs.lib.nixosSystem {
      specialArgs = { inherit inputs; };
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
            extraSpecialArgs = { inherit inputs; };
            users = builtins.listToAttrs (
              map (user: {
                name = user.name;
                value = {
                  imports = [ purposes.homes.${user.name} ];
                  home.stateVersion = lib.mkDefault host.state_version;
                };
              }) (builtins.filter (user: user.home_manager or true) users)
            );
          };
        }
        purposes.nixos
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
    in
    home-manager.lib.homeManagerConfiguration {
      pkgs = import nixpkgs { inherit system overlays; };
      extraSpecialArgs = { inherit inputs; };
      modules = [
        ({ lib, pkgs, ... }: {
          home.username = username;
          home.homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/${username}" else "/home/${username}";
          home.stateVersion = lib.mkDefault host.state_version;
        })
        (generated name).homes.${username}
      ]
      ++ modules;
    };
}
