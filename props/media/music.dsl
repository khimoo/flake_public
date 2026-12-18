make_music <= { unsafe("make_music.nix"), music_production, use_ai_agents, mimikopi }
mimikopi <= { unsafe("mimikopi.nix"), gpu_queue }
music_production <= {
  unsafe("music_production.nix"),
  pipewire,
  nixos.musnix.enable = true,
  nixos.musnix.kernel.realtime = false,
  nixos.musnix.rtirq.enable = true,
  nixos.musnix.das_watchdog.enable = true
}
practice_piano <= { unsafe("practice_piano.nix"), gui_apps, brave }
