hsa_override:
{
  pkgs,
  config,
  ...
}:
let
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue-next { };
  env = pkgs.callPackage ./mimikopi-env {
    dataDir = "${config.home.homeDirectory}/.local/share/mimikopi";
    hsaOverrideGfxVersion = hsa_override;
  };
in
{
  local.gpuQueue.tasks.mimikopi = {
    command = [ "${env}/bin/mimikopi-env" ];
    # 実測していない仮の値（docs/howtouse/local-llm.md の「必要な VRAM を測る」）。
    requiredVramMiB = 6000;
  };
  home.packages = [
    (pkgs.writeShellApplication {
      name = "mimikopi-env";
      text = ''
        # GPU の順番を取らないので、torch に GPU を見せない。
        export HIP_VISIBLE_DEVICES=-1
        exec ${env}/bin/mimikopi-env "$@"
      '';
    })
    (pkgs.writeShellApplication {
      name = "mimikopi-gpu";
      runtimeInputs = [ gpu-queue ];
      text = ''
        if [ "$#" -eq 0 ]; then
          echo "usage: mimikopi-gpu COMMAND [ARGS...]" >&2
          exit 2
        fi
        # mimikopi-env の中から呼んだときのため。
        unset HIP_VISIBLE_DEVICES
        exec gpu-queue run mimikopi "$@"
      '';
    })
  ];
}
