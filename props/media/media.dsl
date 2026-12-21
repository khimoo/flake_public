draw(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./draw.home.nix
  ```,
  inkscape(m, u), use_ai_agents(m, u)
}
inkscape(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./inkscape.home.nix
  ```,
  gui(m, u),
  pkgs.inkscape in home.home.packages(m, u)
}
media(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./media.home.nix
  ```,
  use_ai_agents(m, u)
}
obs(m, u) <= {
  gui(m, u),
  home.programs.obs-studio.enable(m, u) = true,
  pkgs.obs-studio-plugins.input-overlay in home.programs.obs-studio.plugins(m, u)
}
share_hands(m, u) <= { obs(m, u), showmethekey(m, u) }
showmethekey(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./showmethekey.home.nix
  ```,
  gui_apps(m, u)
}
