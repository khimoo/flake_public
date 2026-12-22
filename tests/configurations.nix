# The fixture configurations the tests evaluate beside the real hosts (tests/default.nix). Each fixture is
# a purpose selection (tests/hosts/<name>.dsl) plus its accounts and feature inputs
# (tests/hosts/<name>.nix), compiled with the same purposes library and evaluated with the same modules
# the real hosts get. The fixtures read the fictional owner of tests/owner.nix.
{
  inputs,
  owner ? import ./owner.nix,
}:
let
  inherit (inputs) nixpkgs home-manager;
  inherit (nixpkgs) lib;
  overlays = import ../overlays/all.nix { inherit inputs; };

  # Assets imported by the repository's modules outside props/, the ones the real hosts compile with too.
  assets = [
    ../projects
    ../secrets
    ../scripts/ci/flake-deploy.py
    ../scripts/ci/gcs-object.py
  ];

  # The purposes plan of one fixture, compiled for the system that evaluates it.
  planOf =
    name:
    (inputs.purposes.lib.forSystem "x86_64-linux").compile {
      from = [ ../props (./hosts + "/${name}.dsl") ] ++ assets;
    };

  # A fixture host as a NixOS configuration.
  mkFixtureSystem =
    name:
    nixpkgs.lib.nixosSystem {
      specialArgs = { inherit inputs; };
      modules = [
        {
          nixpkgs = {
            hostPlatform = "x86_64-linux";
            inherit overlays;
          };
          networking.hostName = name;
        }
        (./hosts + "/${name}.nix")
        ../hosts/owner-options.nix
        { local.owner = owner; }
        ../lib/systemd-ordering.nix
        ./fixtures/new-host.nix
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            backupFileExtension = "bak";
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = { inherit inputs; };
            # The owner option reaches every managed account's home, where the selected modules read it.
            sharedModules = [
              ../hosts/owner-options.nix
              { local.owner = owner; }
              { home.stateVersion = lib.mkDefault "25.11"; }
            ];
          };
        }
        ((planOf name).nixos name)
      ];
    };

  # The standalone home of the test-darwin fixture, for the Mac host that is not declared yet
  # (docs/architecture/purpose-config.md). Linux builders only evaluate it.
  mkDarwinHome = home-manager.lib.homeManagerConfiguration {
    pkgs = import nixpkgs {
      system = "aarch64-darwin";
      inherit overlays;
    };
    extraSpecialArgs = { inherit inputs; };
    modules = [
      ((planOf "test-darwin").standalone "test-darwin" "test")
      ../hosts/owner-options.nix
      { local.owner = owner; }
      ./hosts/test-darwin.nix
    ];
  };
in
{
  inherit mkFixtureSystem mkDarwinHome;
}