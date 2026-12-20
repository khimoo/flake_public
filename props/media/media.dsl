draw <= {
  @hm.unsafe ```nix
    import ./draw.home.nix
  ```,
  inkscape, use_ai_agents
}
inkscape <= {
  @hm.unsafe ```nix
    import ./inkscape.home.nix
  ```,
  gui,
  pkgs.inkscape in @hm.home.packages
}
media <= {
  @hm.unsafe ```nix
    import ./media.home.nix
  ```,
  use_ai_agents
}
obs <= {
  gui,
  @hm.programs.obs-studio.enable = true,
  pkgs.obs-studio-plugins.input-overlay in @hm.programs.obs-studio.plugins
}
share_hands <= { obs, showmethekey }
showmethekey <= {
  @hm.unsafe ```nix
    import ./showmethekey.home.nix
  ```,
  gui_apps
}
