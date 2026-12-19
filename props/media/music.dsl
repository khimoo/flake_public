make_music <= { unsafe("make_music.home.nix"), music_production, use_ai_agents, mimikopi }
mimikopi <= { unsafe("mimikopi.home.nix"), unsafe("mimikopi.user.nix"), gpu_queue, assume("x86_64_linux"), assume("rocm_compute") }
music_production <= {
  unsafe("music_production.home.nix"), unsafe("music_production.nixos.nix"), unsafe("music_production.user.nix"),
  pipewire,
  nixos.musnix.enable = true,
  nixos.musnix.kernel.realtime = false,
  nixos.musnix.rtirq.enable = true,
  nixos.musnix.das_watchdog.enable = true
}
practice_piano <= { unsafe("practice_piano.home.nix"), gui_apps, brave }
