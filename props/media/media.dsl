draw <= { unsafe("draw.home.nix"), inkscape, use_ai_agents }
inkscape <= {
  unsafe("inkscape.home.nix"),
  gui,
  pkgs.inkscape in home.home.packages
}
media <= { unsafe("media.home.nix"), use_ai_agents }
obs <= {
  gui,
  home.programs.obs-studio.enable = true,
  pkgs.obs-studio-plugins.input-overlay in home.programs.obs-studio.plugins
}
share_hands <= { obs, showmethekey }
showmethekey <= { unsafe("showmethekey.home.nix"), gui_apps }
