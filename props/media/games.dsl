blender <= {
  unsafe("blender.nix"),
  gamemode,
  nixos.hardware.graphics.enable = true
}
game <= { steam, minecraft, gamemode, use_ai_agents }
game_development <= { blender, use_ai_agents }
gamemode <= {
  unsafe("gamemode.nix"),
  nixos.programs.gamemode.enable = true,
  pkgs.mangohud in nixos.environment.systemPackages,
  pkgs.numactl in nixos.environment.systemPackages
}
minecraft <= { unsafe("minecraft.nix"), gui_apps, minecraft_backup }
minecraft_backup <= { unsafe("minecraft_backup.nix"), failure_notify }
steam <= {
  unsafe("steam.nix"),
  gamemode, pipewire,
  nixos.programs.steam.enable = true,
  nixos.programs.gamescope.enable = true,
  nixos.programs.gamescope.capSysNice = true,
  nixos.programs.gamescope.enableWsi = true,
  nixos.hardware.graphics.enable32Bit = true,
  nixos.services.pipewire.alsa.support32Bit = true
}
