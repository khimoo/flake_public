# Checks that belong to no single feature: the repository's documents and commands (scripts/), the
# projects, the test between two projects, and the patches of the overlays.
{
  pkgs,
  inputs,
  python,
  ...
}:
{
  # The repository's documents: links, anchors and indexes.
  docs = pkgs.runCommand "docs" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    python ${../scripts/check-docs.py} ${../.}
    touch "$out"
  '';

  aiboard = pkgs.callPackage ../projects/aiboard {
    hermes-agent = inputs.hermes-agent.packages.x86_64-linux.default;
  };

  flake-deploy = python "flake-deploy" ../scripts/ci/tests/flake-deploy.py {
    tools = [ pkgs.git ];
    repo = [
      ../scripts/ci/flake-deploy.py
      ../scripts/ci/gcs-object.py
    ];
  };

  gpu-queue = pkgs.callPackage ../projects/gpu-queue { };

  # Two Hermes interpreters with the PLaMo plugin share one GPU queue daemon and one translation server.
  gpu-queue-translation =
    pkgs.runCommand "gpu-queue-translation"
      { nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) ]; }
      ''
        export HOME="$TMPDIR"
        python3 -B ${./gpu-queue-translation.py} \
          ${pkgs.callPackage ../projects/gpu-queue { }} ${pkgs.callPackage ../projects/plamo-translate { }}
        touch "$out"
      '';

  plamo-translate = pkgs.callPackage ../projects/plamo-translate { };

  # The kitty side of smart-splits, with the local patch of the overlay, a real PTY and Neovim, and a kitty
  # that answers only the layout query.
  smart-splits-kitty =
    let
      kitty = pkgs.writeShellScriptBin "kitty" ''
        test "$*" = '@ ls' || exit 1
        printf '[]\n'
      '';
      overlaid = import inputs.nixpkgs {
        system = "x86_64-linux";
        overlays = import ../overlays/all.nix { inherit inputs; };
      };
    in
    python "smart-splits-kitty" ./smart-splits-kitty.py {
      tools = [
        pkgs.neovim
        kitty
      ];
      args = [ overlaid.vimPlugins.smart-splits-nvim ];
    };

  tailnet-gate = pkgs.callPackage ../projects/tailnet-gate { };
}
