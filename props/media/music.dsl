make_music(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./make_music.home.nix
  ```,
  music_production(m, u), use_ai_agents(m, u), mimikopi(m, u)
}
mimikopi(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./mimikopi.home.nix
  ```,
  nixos.unsafe(m, u) ```nix
    import ./mimikopi.user.nix
  ```,
  gpu_queue(m, u)
}
music_production(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./music_production.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./music_production.nixos.nix
  ```,
  "audio" in account.extraGroups(m, u),
  pipewire(m),
  nixos.musnix.enable(m) = true,
  nixos.musnix.kernel.realtime(m) = false,
  nixos.musnix.rtirq.enable(m) = true,
  nixos.musnix.das_watchdog.enable(m) = true
}
practice_piano(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./practice_piano.home.nix
  ```,
  gui_apps(m, u), brave(m, u)
}
