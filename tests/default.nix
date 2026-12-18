# The flake's checks. Each check guards one lasting requirement (docs/howtouse/validation.md#恒久テストを残す条件):
#   adapter.nix     the local adapter: how plans become modules, and what it rejects
#   invariants.nix  requirements of the real hosts and of the multi-user fixture that hold for any purposes
#   scripts.nix     runtime behaviour of the repository's scripts and packages, and validators of generated files
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  owner = import ./owner.nix;
  # The real hosts plus the fixture hosts of tests/hosts, which read the owner's values of tests/owner.nix.
  fixtures = import ../lib/configurations.nix {
    inherit inputs owner;
    extraHosts =
      lib.mapAttrs' (file: _: lib.nameValuePair (lib.removeSuffix ".nix" file) (./hosts + "/${file}"))
        (
          lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix ".nix" file) (
            builtins.readDir ./hosts
          )
        );
  };

  # A check that fails with the name of every requirement whose condition is false.
  holds =
    name: requirements:
    let
      failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) requirements);
    in
    pkgs.runCommand name { } (
      if failed == [ ] then
        ''touch "$out"''
      else
        ''
          printf '%s\n' ${lib.escapeShellArgs failed} >&2
          exit 1
        ''
    );

  # A check that builds only if planning host stops with an error that contains message.
  # Planning reads the host files below root, with owner as the owner's values. The nodes come
  # from the planner outside, so the inner evaluation needs no store, and module evaluation runs
  # only as far as modules.check goes (public values, writes and the shape of each setting).
  rejects =
    {
      name,
      root ? ../.,
      hostFiles ? fixtures.hostFiles,
      owner ? args.owner,
      host,
      message,
    }:
    let
      outer = import ../lib/purpose-config.nix {
        inherit
          root
          hostFiles
          owner
          pkgs
          ;
        purposeSrc = inputs.purposes;
      };
      relative = lib.mapAttrs (_: file: lib.removePrefix "${toString root}/" (toString file)) hostFiles;
      expression = pkgs.writeText "${name}.nix" ''
        let
          pkgs = import ${inputs.nixpkgs} {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
          # The interpolation carries the root into the sandbox; the host files lie below it.
          root = /. + "${root}";
          purposes = import ${../lib}/purpose-config.nix {
            inherit pkgs root;
            purposeSrc = "${inputs.purposes}";
            hostFiles = builtins.mapAttrs (_: file: root + "/''${file}") (builtins.fromJSON ${builtins.toJSON (builtins.toJSON relative)});
            owner = builtins.fromJSON ${builtins.toJSON (builtins.toJSON owner)};
            planned = builtins.fromJSON ${builtins.toJSON (builtins.toJSON outer.planned)};
          };
        in
        (purposes.modules ${builtins.toJSON host}).check {
          inherit pkgs;
          lib = import ${inputs.home-manager}/modules/lib/stdlib-extended.nix pkgs.lib;
          config = { };
          inputs = { };
        }
      '';
    in
    pkgs.runCommand name { nativeBuildInputs = [ pkgs.nix ]; } ''
      export HOME="$TMPDIR" NIX_STATE_DIR="$TMPDIR/state" NIX_CONF_DIR="$TMPDIR"
      if nix-instantiate --eval --strict --store dummy:// ${expression} > /dev/null 2> log; then
        echo "planning ${host} did not stop" >&2
        exit 1
      fi
      grep -F -- ${lib.escapeShellArg message} log || { cat log; exit 1; }
      touch "$out"
    '';

  args = {
    inherit
      lib
      pkgs
      inputs
      owner
      fixtures
      holds
      rejects
      ;
    real = inputs.self.nixosConfigurations;
  };
in
{
  x86_64-linux =
    import ./adapter.nix args // import ./invariants.nix args // import ./scripts.nix args;

  # The shared CLI purposes of tests/hosts/test-darwin.nix evaluate as an aarch64-darwin home, for the
  # Mac host that is not declared yet (docs/architecture/purpose-config.md). Linux builders only evaluate it.
  aarch64-darwin.darwin-home =
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = import inputs.nixpkgs {
        system = "aarch64-darwin";
        inherit (fixtures) overlays;
      };
      extraSpecialArgs = { inherit inputs; };
      modules = [
        {
          home.username = "test";
          home.homeDirectory = "/Users/test";
          home.stateVersion = fixtures.hosts.test-darwin.state_version;
        }
        # The plan is made with the Linux planner, so no darwin builder is needed.
        ((fixtures.purposesFor pkgs).modules "test-darwin").homes.test
      ];
    }).activationPackage;
}
