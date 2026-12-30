hsa_override:
{
  pkgs,
  config,
  ...
}:
let
  gpu-queue = pkgs.callPackage ../../projects/gpu-queue { };
  env = pkgs.callPackage ./mimikopi-env {
    dataDir = "${config.home.homeDirectory}/.local/share/mimikopi";
    hsaOverrideGfxVersion = hsa_override;
    extraPackages = [
      (pkgs.callPackage ./stem-fission { weightsDir = "${config.xdg.dataHome}/stem-fission/weights"; })
    ];
  };
  mimikopi-env = pkgs.writeShellApplication {
    name = "mimikopi-env";
    text = ''
      # GPU の順番を取らないので、torch に GPU を見せない。
      export HIP_VISIBLE_DEVICES=-1
      exec ${env}/bin/mimikopi-env "$@"
    '';
  };
  mimikopi-gpu = pkgs.writeShellApplication {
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
  };
in
{
  local.gpuQueue.tasks.mimikopi = {
    command = [ "${env}/bin/mimikopi-env" ];
    # 最も多く使う stem-fission が、この値に収まるように自分で制限する（stem-fission/separate.py の VRAM_LIMIT）。
    # ほかのモデルは、4 秒か 10 秒の合成音で最大 2583 MiB（yourmt3）だった。長い音源での最大値は分かっていない。
    requiredVramMiB = 6000;
  };
  home.packages = [
    mimikopi-env
    mimikopi-gpu
    (pkgs.writeShellApplication {
      name = "stem-fission";
      runtimeInputs = [
        mimikopi-env
        mimikopi-gpu
        pkgs.ffmpeg
      ];
      text = builtins.readFile ./stem-fission/command.sh;
    })
  ];
}
