{
  modules = [
    ./hardware.nix
    # Windows VM の永続定義（props/windows/windows_vm.nixos.nix の libvirtd と対になる）。
    ./win11.nix
    {
      # ゲーム実行中に GameMode が適用するこのマシン固有の GPU / CPU 最適化値（props/media/gamemode.nixos.nix）。
      # RX 6600 は /sys/class/drm/card1（card0 は起動初期の simpledrm）。
      # 全 32 GiB の物理メモリは NUMA Node 0（CPU 0-7, 16-23）側にあるため、Node 0 に固定してダイ跨ぎを防ぐ。
      local.gamemode = {
        gpu_device = 1;
        amd_performance_level = "high";
        pin_cores = "0-7,16-23";
      };
      # 持ち主の個人リポジトリを pomu のホームに clone する（props/personal/personal_files.home.nix）。
      home-manager.users.pomu.local.personalFiles.repos = [
        {
          url = "git@github.com:khimoo/llm-wikis.git";
          dest = "sagyo/llm-wikis";
        }
        {
          url = "git@github.com:khimoo/xsaved.git";
          dest = "sagyo/xsaved";
        }
      ];
    }
  ];
  hostname = "nixos-desktop";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "25.05";
  users = {
    pomu = {
      # xsaved の取得と計算（collect_xsaved）の値は hosts/purposes.dsl の事実。DB は serve_xsaved のホストにある。
    };
    mase = {
      home_manager = false;
      initial_hashed_password = "$6$jQHubQo9MXPX15.x$LSWMJBiOQT75T/HOeMyKlFmWZjl.wTi7CA.m02uFPPJqssvKCMq1..6fGYdjm7HMJhhBAIl1Vbpkuq92gaVbH/";
    };
  };
}
