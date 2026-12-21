{
  pkgs,
  config,
  host,
  ...
}:
let
  gpu_queue = import ../system/gpu_queue.nix { inherit pkgs; };
  env = pkgs.callPackage ./mimikopi-env {
    dataDir = "${config.home.homeDirectory}/.local/share/mimikopi";
    hsaOverrideGfxVersion = host.mimikopi_hsa_override or null;
  };
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "mimikopi-env";
      runtimeInputs = [ gpu_queue.cli ];
      runtimeEnv = { };
      text = ''
        exec gpu-queue run ${env}/bin/mimikopi-env "$@"
      '';
    })
  ];
}
