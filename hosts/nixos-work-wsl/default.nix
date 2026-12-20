{
  from = [ ../../props ];
  modules = [
    ./hardware.nix
    ./isolation.nix
  ];
  hostname = "nixos-work-wsl";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "26.05";
  purposes = [
    "japanese_environment"
    "maintain_nix_store"
    "low_priority_nix"
    "sudo_ssh_agent"
    "home_manager_cli"
    "allow_unfree"
    "windows_start_menu"
  ];
  users = {
    nixos = {
      purposes = [
        # 権限
        "system_administration"
        "passwordless_rebuild"
        "network_manager_access"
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
    };
  };
}
