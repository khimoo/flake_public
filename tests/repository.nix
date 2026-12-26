# Checks that belong to no single feature: the repository's documents and commands (scripts/), the
# projects, and the test between two projects.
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

  gpu-queue-next = pkgs.callPackage ../projects/gpu-queue-next { };

  # Two PLaMo hooks share one GPU queue daemon and one translation server.
  gpu-queue-translation =
    pkgs.runCommand "gpu-queue-translation"
      { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        export HOME="$TMPDIR"
        python3 -B ${./gpu-queue-translation.py} \
          ${pkgs.callPackage ../projects/gpu-queue { }} ${pkgs.callPackage ../projects/plamo-translate { }}
        touch "$out"
      '';

  plamo-lens = pkgs.callPackage ../projects/plamo-lens { };

  plamo-translate = pkgs.callPackage ../projects/plamo-translate { };

  tailnet-gate = pkgs.callPackage ../projects/tailnet-gate { };
}
