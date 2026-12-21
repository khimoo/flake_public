{
  modules = [ ./hardware.nix ];
  hostname = "nixos-desktop";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "25.05";
  # データ用ディスクの @backup をマウントする場所。minecraft_repo と quaderno_archive は、この下の相対パス。
  backup_dir = "/mnt/backup";
  data_device = "/dev/disk/by-uuid/57ba3e14-4099-4708-a643-edfc45d3eb18";
  turbo_interval_ms = 40;
  echo_cancel_source = "alsa_input.usb-Kingston_HyperX_SoloCast-00.analog-stereo";
  private_repos = [
    {
      url = "git@github.com:khimoo/llm-wikis.git";
      dest = "sagyo/llm-wikis";
    }
    {
      url = "git@github.com:khimoo/xsaved.git";
      dest = "sagyo/xsaved";
    }
  ];
  minecraft_repo = "minecraft/repo";
  minecraft_remote = "gdrive:minecraft-backups";
  quaderno_archive = "quaderno";
  mimikopi_data_subvolume = "@mimikopi";
  mimikopi_hsa_override = "10.3.0";
  # local_llm が GPU に載せる層の数。RX 6600（VRAM 8GB）では 11 層で計算用の作業領域が VRAM からあふれ、
  # プロンプトの処理が 5 分の 1 に落ちた（docs/howtouse/local-llm.md の「GPU に載せる層の数」）。
  local_llm_gpu_layers = 8;
  windows_vm_domain = "win11";
  # VM の永続定義。windows_vm が選ばれたときだけ読み込まれる NixOS モジュール。
  windows_vm_module = ./win11.nix;
  windows_vm_images_subvolume = "@vm";
  # ゲーム実行中に GameMode が適用するこのマシン固有の GPU / CPU 最適化値（props/media/gamemode.nix）。
  # RX 6600 は /sys/class/drm/card1（card0 は起動初期の simpledrm）。
  # 全 32 GiB の物理メモリは NUMA Node 0（CPU 0-7, 16-23）側にあるため、Node 0 に固定してダイ跨ぎを防ぐ。
  gamemode = {
    gpu_device = 1;
    amd_performance_level = "high";
    pin_cores = "0-7,16-23";
  };
  users = {
    pomu = {
      # pomu が動かす xsaved の取得と計算（collect_xsaved）の値。DB は serve_xsaved のホストにある。
      xsaved = {
        # X にログインしているのは Zen ブラウザのプロファイル（Firefox 系なので gallery-dl の firefox で読める）。
        cookies_from_browser = "firefox:/home/pomu/.config/zen/default";
        data_subvolume = "@xsaved";
        hsa_override = "10.3.0";
        check_mount = true;
      };
    };
    mase = {
      home_manager = false;
      initial_hashed_password = "$6$jQHubQo9MXPX15.x$LSWMJBiOQT75T/HOeMyKlFmWZjl.wTi7CA.m02uFPPJqssvKCMq1..6fGYdjm7HMJhhBAIl1Vbpkuq92gaVbH/";
    };
  };
}
