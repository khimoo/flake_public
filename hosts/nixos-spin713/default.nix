{
  from = [ ../../props ];
  modules = [ ./hardware.nix ];
  hostname = "nixos-spin713";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "25.05";
  # 内蔵の画面の接続名。タッチとペンの座標をこの出力に合わせる。
  internal_output = "eDP-1";
  # ビルドはデスクトップに回す。このマシンは 4 スレッドで、/nix も SD カード上にある。
  # デスクトップに繋がらないときに黙って手元でビルドさせず、失敗させて人が判断する。
  local_builds = false;
  echo_cancel_source = "alsa_input.platform-avs_dmic.19.auto.stereo-fallback";
  private_repos = [
    {
      url = "git@github.com:khimoo/llm-wikis.git";
      dest = "sagyo/llm-wikis";
    }
  ];
  nix_uuid = "35e48f86-290c-43f3-9567-f677f2f98a4e";
  swap_device = "/dev/disk/by-uuid/ad09652b-13f2-455f-8614-1488908f71dd";
  keyd_ids = [
    "k:0001:0001"
    "k:18d1:5044"
    "k:18d1:5052"
    "k:0000:0000"
    "k:18d1:5050"
    "k:18d1:504c"
    "k:18d1:503c"
    "k:18d1:5030"
    "k:18d1:503d"
    "k:18d1:505b"
    "k:18d1:5057"
    "k:18d1:502b"
    "k:18d1:5061"
  ];
  purposes = [
    "personal_pc"
    "japanese_environment"
    "maintain_nix_store"
    "low_priority_nix"
    "sudo_ssh_agent"
    "home_manager_cli"
    "allow_unfree"
    "clean_tmp_on_boot"
    "compressed_swap"
    "suspend_then_hibernate"
    "thermal_management"
    "alsa_tools"
    "internal_keyboard"
    "call_audio_virtual_sink"
    "tcp_bbr"
  ];
  users = {
    pomu = {
      purposes = [
        # 権限
        "system_administration"
        "passwordless_rebuild"
        "network_manager_access"
        # このマシンの土台
        "personal_desktop"
        "iio_niri"
        "niri_no_animations"
        "remote_build"
        # 勉強
        "grow_notes"
        "read_materials"
        "follow_communities"
        # 趣味
        "programming"
        "gui_editing"
        "program_on_home_server"
        "gui_edit_on_home_server"
        "draw"
        "media"
        "practice_piano"
        "communicate"
        "restore_desktop_session"
        "use_aiboard"
        "use_xsaved"
        "use_outbound_proxy"
        "gh_oneshot_token"
        "gemini_decisions"
        # 生活管理
        "web_procedures"
        "write_documents"
        # 自分用サーバの画面を受け取る
        "use_remote_desktop"
        # このマシンが引き受けること
        "etc_nixos_link"
        # ユーザーの個人のファイルと秘密
        "personal_files"
      ];
    };
  };
  keyd_settings = {
    main = {
      leftcontrol = "layer(meta)";
      leftmeta = "layer(control)";
      f1 = "back";
      f2 = "forward";
      f3 = "refresh";
      f4 = "f11";
      f5 = "scale";
      f6 = "brightnessdown";
      f7 = "brightnessup";
      f8 = "mute";
      f9 = "volumedown";
      f10 = "volumeup";
      back = "back";
      forward = "forward";
      refresh = "refresh";
      zoom = "f11";
      scale = "scale";
      brightnessdown = "brightnessdown";
      brightnessup = "brightnessup";
      mute = "mute";
      volumedown = "volumedown";
      volumeup = "volumeup";
      sleep = "coffee";
    };
    meta = {
      f1 = "f1";
      f2 = "f2";
      f3 = "f3";
      f4 = "f4";
      f5 = "f5";
      f6 = "f6";
      f7 = "f7";
      f8 = "f8";
      f9 = "f9";
      f10 = "f10";
      back = "f1";
      forward = "f2";
      refresh = "f3";
      zoom = "f4";
      scale = "f5";
      brightnessdown = "f6";
      brightnessup = "f7";
      mute = "f8";
      volumedown = "f9";
      volumeup = "f10";
      sleep = "f12";
    };
    alt = {
      backspace = "delete";
      brightnessdown = "kbdillumdown";
      brightnessup = "kbdillumup";
      f6 = "kbdillumdown";
      f7 = "kbdillumup";
    };
    control = {
      f5 = "print";
      scale = "print";
    };
    controlalt = {
      backspace = "C-A-delete";
    };
  };
}
