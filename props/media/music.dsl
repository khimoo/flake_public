make_music <= {
  hm.unsafe ```nix
    import ./make_music.home.nix
  ```,
  music_production, use_ai_agents, mimikopi
}
mimikopi <= {
  hm.unsafe ```nix
    import ./mimikopi.home.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "mimikopi" ./mimikopi.user.nix
  ```,
  gpu_queue
}
music_production <= {
  hm.unsafe ```nix
    import ./music_production.home.nix
  ```,
  system.unsafe ```nix
    import ./music_production.nixos.nix
  ```,
  "audio" in account.extraGroups,
  pipewire,
  system.musnix.enable = true,
  system.musnix.kernel.realtime = false,
  system.musnix.rtirq.enable = true,
  system.musnix.das_watchdog.enable = true
}
practice_piano <= {
  hm.unsafe ```nix
    import ./practice_piano.home.nix
  ```,
  gui_apps, brave
}
