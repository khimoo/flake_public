blender <= {
  hm.unsafe ```nix
    import ./blender.home.nix
  ```,
  system.unsafe ```nix
    import ./blender.nixos.nix
  ```,
  gamemode,
  system.hardware.graphics.enable = true
}
game <= { steam, minecraft, gamemode, use_ai_agents }
game_development <= { blender, use_ai_agents }
gamemode <= {
  system.unsafe ```nix
    import ./gamemode.nixos.nix
  ```,
  "gamemode" in account.extraGroups,
  system.programs.gamemode.enable = true,
  pkgs.mangohud in system.environment.systemPackages,
  pkgs.numactl in system.environment.systemPackages
}
minecraft <= {
  hm.unsafe ```nix
    import ./minecraft.home.nix
  ```,
  gui_apps, minecraft_backup
}
minecraft_backup <= {
  hm.unsafe ```nix
    import ./minecraft_backup.home.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "minecraft_backup" ./minecraft_backup.user.nix
  ```,
  backup_storage, failure_notify
}
steam <= {
  system.unsafe ```nix
    import ./steam.nixos.nix
  ```,
  gamemode, pipewire,
  system.programs.steam.enable = true,
  system.programs.gamescope.enable = true,
  system.programs.gamescope.capSysNice = true,
  system.programs.gamescope.enableWsi = true,
  system.hardware.graphics.enable32Bit = true,
  system.services.pipewire.alsa.support32Bit = true
}
