{ pkgs }:
{
  needs = [
    "x86_64_linux"
    "rocm_compute"
  ];
  user_nixos =
    { host, user }:
    {
      # 手で subvol を作る前でも起動できるよう nofail にする。書き込み前の mount 確認は mimikopi が行う。
      fileSystems."${user.home}/.local/share/mimikopi" = {
        device = host.data_device;
        fsType = "btrfs";
        options = [
          "subvol=${host.mimikopi_data_subvolume}"
          "noatime"
          "compress=zstd"
          "nofail"
        ];
      };
    };
  home =
    {
      host,
      user,
      gpu_queue,
    }:
    let
      env = pkgs.callPackage ../../packages/mimikopi-env {
        dataDir = "${user.home}/.local/share/mimikopi";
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
    };
}
