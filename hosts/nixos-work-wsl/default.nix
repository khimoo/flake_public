{
  from = [ ../../props ];
  modules = [ ./configuration.nix ];
  hostname = "nixos-work-wsl";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "26.05";
  timezone = "Asia/Tokyo";
  purposes = [ "automatic_gc" ];
  users = {
    nixos = {
      purposes = [
        # このマシンの土台
        "wsl_default_user"
        "gui"
        # 仕事
        "programming_without_ai"
        # ng で編集し、日本語は fcitx5 と Meltype で打つ
        "gui_editing"
        "japanese_input_wslg"
        # このマシンが引き受けること
        "etc_nixos_link"
      ];
      admin = true;
    };
  };
}
