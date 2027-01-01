blender(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./blender.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./blender.nixos.nix
  ```,
  gamemode(m, u), gui_apps(m, u),
  nixos.hardware.graphics.enable(m) = true
}
game(m, u) <= { steam(m, u), heroic(m, u), minecraft(m, u), gamemode(m, u), use_ai_agents(m, u) }
game_development(m, u) <= { blender(m, u), use_ai_agents(m, u) }
gamemode(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gamemode.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./gamemode.nixos.nix
  ```,
  gpu_queue(m, u),
  "gamemode" in account.extraGroups(m, u),
  nixos.local.gamemode.gpu_device(m) = gpu_device(m),
  nixos.programs.gamemode.enable(m) = true,
  pkgs.mangohud in nixos.environment.systemPackages(m),
  pkgs.numactl in nixos.environment.systemPackages(m)
}
heroic(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./heroic.home.nix
  ```,
  gui_apps(m, u), proton(m, u),
  home.local.gui_apps.heroic.pkg(m, u) = pkgs.heroic,
  home.local.gui_apps.heroic.gpu(m, u) = "main",
  home.local.gui_apps.heroic.bin(m, u) = "heroic",
  home.local.gui_apps.heroic.chromium(m, u) = true
}
minecraft(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./minecraft.home.nix
  ```,
  gui_apps(m, u), minecraft_backup(m, u),
  home.local.gui_apps.prismlauncher.pkg(m, u) = pkgs.prismlauncher,
  home.local.gui_apps.prismlauncher.gpu(m, u) = "main"
}
minecraft_backup(m, u) <= {
  home.unsafe(m, u, backup_dir(m), data_device(m), minecraft_repo(m), minecraft_remote(m)) ```nix
    import ./minecraft_backup.home.nix
  ```,
  nixos.unsafe(m, u, backup_dir(m), minecraft_repo(m)) ```nix
    import ./minecraft_backup.user.nix
  ```,
  backup_storage(m), failure_notify(m, u)
}
proton(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./proton.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./proton.nixos.nix
  ```,
  gamemode(m, u), pipewire(m),
  nixos.hardware.graphics.enable32Bit(m) = true,
  nixos.services.pipewire.alsa.support32Bit(m) = true
}
steam(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./steam.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./steam.nixos.nix
  ```,
  proton(m, u),
  home.programs.steam.config.enable(m, u) = true,
  home.programs.steam.config.defaultCompatTool(m, u) = "GE-Proton",
  nixos.programs.steam.enable(m) = true,
  nixos.programs.gamescope.enable(m) = true,
  nixos.programs.gamescope.capSysNice(m) = true,
  nixos.programs.gamescope.enableWsi(m) = true
}
