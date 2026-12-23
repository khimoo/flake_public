{
  config,
  lib,
  pkgs,
  ...
}:
let
  gpu_queue = import ./gpu_queue.nix { inherit pkgs; };
  # PolyStrata が動いていないホストでは、GPU は空いていると答える。
  release = pkgs.callPackage ../agents/polystrata/release.nix { };
in
{
  # デーモンに渡す翻訳サーバのコマンド。書けるのは1つの機能だけ（translate_claude）。
  options.local.gpu_queue.server = lib.mkOption {
    type = lib.types.nullOr (lib.types.uniq lib.types.path);
    default = null;
  };
  config = {
    home.packages = [ gpu_queue.cli ];
    systemd.user.services.gpu-queue = {
      Unit = {
        Description = "GPU の計算を受け付け順に実行する";
      };
      Service = {
        ExecStart = lib.concatStrings (
          [
            gpu_queue.cli
            "/bin/gpu-queue daemon --release "
            release
            "/bin/polystrata-release"
          ]
          ++ lib.optional (config.local.gpu_queue.server != null) " ${config.local.gpu_queue.server}"
        );
        Restart = "on-failure";
        KillMode = "control-group";
        TimeoutStopSec = 5;
        UMask = "0077";
      };
      Install = {
        WantedBy = [ "default.target" ];
      };
    };
  };
}
