# nixos-desktop: このマシンの値とアカウント。利用目的の選択は hosts/purposes.dsl。
{
  config,
  lib,
  ...
}:
{
  imports = [
    ./hardware.nix
    # Windows VM の永続定義（props/windows/windows_vm.nixos.nix の libvirtd と対になる）。
    ./win11.nix
  ];

  networking.hostName = "nixos-desktop";
  system.stateVersion = "25.05";

  users.users = {
    pomu = {
      isNormalUser = true;
      description = "pomu";
      # xsaved の取得と計算（collect_xsaved）の値は hosts/purposes.dsl の事実。DB は serve_xsaved のホストにある。
    };
    mase = {
      isNormalUser = true;
      description = "mase";
      initialHashedPassword = "$6$jQHubQo9MXPX15.x$LSWMJBiOQT75T/HOeMyKlFmWZjl.wTi7CA.m02uFPPJqssvKCMq1..6fGYdjm7HMJhhBAIl1Vbpkuq92gaVbH/";
    };
  };

  home-manager.users.pomu.home.stateVersion = lib.mkDefault "25.05";

  assertions = [
    {
      # mase は Home Manager の管理外（ホームは本人が管理し、このリポジトリから変更しない）。
      # 選ばれた規則が mase のホームを構成したら、黙って入れずに評価を止める。
      assertion = !(config.home-manager.users ? mase);
      message = "nixos-desktop: mase has no Home Manager, but selected rules configure a home";
    }
  ];

  # ゲーム実行中に GameMode が適用するこのマシン固有の GPU / CPU 最適化値（props/media/gamemode.nixos.nix）。
  # RX 6600 は /sys/class/drm/card2（card0 は起動初期の simpledrm、card1 は GTX 680）。
  # GameMode は番号でしか GPU を選べない。番号はドライバの読み込み順で決まる。
  # 全 32 GiB の物理メモリは NUMA Node 0（CPU 0-7, 16-23）側にあるため、Node 0 に固定してダイ跨ぎを防ぐ。
  local.gamemode = {
    gpu_device = 2;
    amd_performance_level = "high";
    pin_cores = "0-7,16-23";
  };

  # Niri が描画に使う GPU（GTX 680）。RX 6600 の VRAM と計算を AI とゲームに空ける。
  # EIZO と iiyama も GTX 680 につなぐ。別の GPU につないだ画面には、Niri が毎フレームをコピーする。
  # PCI の番号は、カードを足すと変わりうる。RX 6600（0000:43:00.0）に戻すときは、ここの番号だけを変える。
  home-manager.users.pomu.local.niri_config.render_device = [
    { debug = [ "render-drm-device \"/dev/dri/by-path/pci-0000:0b:00.0-render\"" ]; }
  ];
  # アプリが既定で使う GPU（RX 6600 の vendor:device）。! は、Vulkan のアプリからほかの GPU を隠す。
  # llama.cpp は、見えている GPU の全部にモデルを分けて載せる。
  home-manager.users.pomu.systemd.user.sessionVariables.DRI_PRIME = "1002:73ff!";
  # 描画の軽いアプリは Niri と同じ GPU で描く。子のプロセスにも伝わるので、端末やランチャーは入れない。
  home-manager.users.pomu.local.gui_apps_on_niri_gpu = [
    "discord.desktop"
    "slack.desktop"
    "spotify.desktop"
    "thunderbird.desktop"
  ];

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