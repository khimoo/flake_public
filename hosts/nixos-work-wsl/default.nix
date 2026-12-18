{ framework }:
framework.host {
  props = [ ../../props ];
  hostname = "nixos-work-wsl";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "26.05";
  timezone = "Asia/Tokyo";
  machine = "machine_nixos_work_wsl";
  users = [
    {
      name = "nixos";
      purposes = [
        # 仕事
        "programming_without_ai"
        # ng で編集し、日本語は fcitx5 と Meltype で打つ
        "gui_editing"
        "japanese_input_wslg"
        # このマシンが引き受けること
        "etc_nixos_link"
      ];
      admin = true;
    }
  ];
}
