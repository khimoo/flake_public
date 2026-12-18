draw <= { unsafe("draw.nix"), inkscape, use_ai_agents }
inkscape <= {
  unsafe("inkscape.nix"),
  gui,
  pkgs.inkscape in home.home.packages
}
media <= { unsafe("media.nix"), use_ai_agents }
obs <= {
  unsafe("obs.nix"),
  gui,
  home.programs.obs-studio.enable = true,
  pkgs.obs-studio-plugins.input-overlay in home.programs.obs-studio.plugins
}
share_hands <= { obs, showmethekey }
showmethekey <= { unsafe("showmethekey.nix"), gui_apps }
