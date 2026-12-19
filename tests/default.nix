# The flake's checks. Each check guards one lasting requirement (docs/howtouse/validation.md#恒久テストを残す条件):
#   adapter.nix                 the local adapter: how plans become modules, and what it rejects
#   invariants.nix              requirements of the real hosts and of the multi-user fixture that hold for any purposes
#   repository.nix              checks that belong to no feature: documents, repository commands, projects, overlays
#   props/**/tests/default.nix  the checks of the features beside them: their scripts, packages and generated files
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

  real = inputs.self.nixosConfigurations;
  hosts = lib.mapAttrsToList (_: h: h.config) real;
  homes = lib.concatMap (host: lib.attrValues host.home-manager.users) hosts;
  # The distinct packages that real users and hosts install, by name.
  deployed =
    match:
    lib.unique (
      builtins.filter (p: match (p.name or "")) (
        lib.concatMap (u: u.home.packages) homes ++ lib.concatMap (h: h.environment.systemPackages) hosts
      )
    );

  # Runs the Python test file test as the check name, with the arguments args (paths are copied to the
  # store) and the environment env. A test that finds its script beside it in the repository lists the
  # script in repo, and runs from a copy of the repository that holds only those files.
  python =
    name: test:
    {
      tools ? [ ],
      env ? { },
      args ? [ ],
      repo ? [ ],
    }:
    let
      source = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions ([ test ] ++ repo);
      };
    in
    pkgs.runCommand name ({ nativeBuildInputs = [ pkgs.python3 ] ++ tools; } // env) ''
      export HOME="$TMPDIR"
      python ${if repo == [ ] then test else "${source}/${lib.path.removePrefix ../. test}"} ${
        lib.concatMapStringsSep " " (arg: "${arg}") args
      }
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
      real
      hosts
      homes
      deployed
      python
      ;
    named = name: deployed (n: n == name);
    # Builds when every derivation of drvs builds.
    all = name: drvs: pkgs.runCommand name { inherit drvs; } ''touch "$out"'';
    # Script texts of a fixture home, with the home directory and the tools replaced by markers that the
    # test fills in, so the test runs them against fake tools.
    mockPaths =
      home: text:
      builtins.unsafeDiscardStringContext (
        builtins.replaceStrings
          [
            home
            (toString pkgs.git)
            (toString pkgs.sops)
          ]
          [ "@test-home@" "@tools@" "@tools@" ]
          text
      );
    package =
      user: name:
      lib.findFirst (p: (p.name or "") == name) (throw "${name} is not installed") user.home.packages;
    # The single home of tests/hosts/test-agents.nix, and the users of the multi-user fixture host.
    agentsHome = (fixtures.mkHome { name = "test-agents"; }).config;
    fixtureUsers =
      (fixtures.mkSystem {
        hostname = "test-agents-users";
        modules = [ ./fixtures/new-host.nix ];
      }).config.home-manager.users;
  };

  # Every tests/default.nix below props, so the checks of a feature move and go with its directory.
  featureTests =
    directory:
    lib.concatLists (
      lib.mapAttrsToList (
        name: type:
        let
          path = directory + "/${name}";
        in
        if type != "directory" then
          [ ]
        else if name == "tests" then
          lib.optional (builtins.pathExists (path + "/default.nix")) (path + "/default.nix")
        else
          featureTests path
      ) (builtins.readDir directory)
    );
  # The checks of all files in one set; a name that two files define stops the evaluation.
  merge = builtins.foldl' (
    acc: checks:
    let
      twice = builtins.attrNames (builtins.intersectAttrs acc checks);
    in
    if twice != [ ] then throw "tests: the check ${builtins.head twice} is defined twice" else acc // checks
  ) { };
in
{
  x86_64-linux = merge (
    map (file: import file args) (
      [
        ./adapter.nix
        ./invariants.nix
        ./repository.nix
      ]
      ++ featureTests ../props
    )
  );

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
