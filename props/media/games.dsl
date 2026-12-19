blender <= {
  unsafe("blender.home.nix"), unsafe("blender.nixos.nix"),
  gamemode,
  nixos.hardware.graphics.enable = true,
  assume("rocm_compute")
}
game <= { steam, minecraft, gamemode, use_ai_agents }
game_development <= { blender, use_ai_agents }
gamemode <= {
  unsafe("gamemode.nixos.nix"), unsafe("gamemode.user.nix"),
  nixos.programs.gamemode.enable = true,
  pkgs.mangohud in nixos.environment.systemPackages,
  pkgs.numactl in nixos.environment.systemPackages,
  assume("nixos_system")
}
minecraft <= { unsafe("minecraft.home.nix"), gui_apps, minecraft_backup }
minecraft_backup <= { unsafe("minecraft_backup.home.nix"), unsafe("minecraft_backup.user.nix"), failure_notify }
steam <= {
  unsafe("steam.nixos.nix"),
  gamemode, pipewire,
  nixos.programs.steam.enable = true,
  nixos.programs.gamescope.enable = true,
  nixos.programs.gamescope.capSysNice = true,
  nixos.programs.gamescope.enableWsi = true,
  nixos.hardware.graphics.enable32Bit = true,
  nixos.services.pipewire.alsa.support32Bit = true,
  assume("nixos_system")
}
