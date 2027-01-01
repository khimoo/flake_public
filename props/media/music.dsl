make_music(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./make_music.home.nix
  ```,
  gui_apps(m, u), music_production(m, u), use_ai_agents(m, u), mimikopi(m, u),
  home.local.gui_apps.transcribe.pkg(m, u) = pkgs.transcribe,
  home.local.gui_apps.transcribe.gpu(m, u) = "main",
  home.local.gui_apps.vmpk.pkg(m, u) = pkgs.vmpk,
  home.local.gui_apps.vmpk.gpu(m, u) = "main"
}
mimikopi(m, u) <= {
  home.unsafe(m, u, mimikopi_hsa_override(m)) ```nix
    import ./mimikopi.home.nix
  ```,
  nixos.unsafe(m, u, data_device(m), mimikopi_data_subvolume(m)) ```nix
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
  pipewire(m), gui_apps(m, u),
  nixos.musnix.enable(m) = true,
  nixos.musnix.kernel.realtime(m) = false,
  nixos.musnix.rtirq.enable(m) = true,
  nixos.musnix.das_watchdog.enable(m) = true,
  home.local.gui_apps.qpwgraph.pkg(m, u) = pkgs.qpwgraph,
  home.local.gui_apps.qpwgraph.gpu(m, u) = "main",
  home.local.gui_apps.pavucontrol.pkg(m, u) = pkgs.pavucontrol,
  home.local.gui_apps.pavucontrol.gpu(m, u) = "main"
}
practice_piano(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./practice_piano.home.nix
  ```,
  gui_apps(m, u), brave(m, u)
}
