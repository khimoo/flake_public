draw(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./draw.home.nix
  ```,
  gui_apps(m, u), inkscape(m, u), use_ai_agents(m, u),
  home.local.gui_apps.krita.pkg(m, u) = pkgs.krita,
  home.local.gui_apps.krita.gpu(m, u) = "main",
  home.local.gui_apps.mypaint.pkg(m, u) = pkgs.mypaint,
  home.local.gui_apps.mypaint.gpu(m, u) = "main"
}
inkscape(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./inkscape.home.nix
  ```,
  gui_apps(m, u),
  home.local.gui_apps.inkscape.pkg(m, u) = pkgs.inkscape,
  home.local.gui_apps.inkscape.gpu(m, u) = "main"
}
media(m, u) <= {
  gui_apps(m, u), use_ai_agents(m, u),
  pkgs.yt-dlp in home.home.packages(m, u),
  home.local.gui_apps.vlc.pkg(m, u) = pkgs.vlc,
  home.local.gui_apps.vlc.gpu(m, u) = "main",
  home.local.gui_apps.digikam.pkg(m, u) = pkgs.digikam,
  home.local.gui_apps.digikam.gpu(m, u) = "main",
  home.local.gui_apps.spotify.pkg(m, u) = pkgs.spotify,
  home.local.gui_apps.spotify.gpu(m, u) = "compositor",
  home.local.gui_apps.spotify.bin(m, u) = "spotify",
  home.local.gui_apps.spotify.desktop(m, u) = "spotify.desktop",
  home.local.gui_apps.spotify.mime(m, u) = ["x-scheme-handler/spotify"],
  home.local.gui_apps.spotify.wayland(m, u) = true
}
obs(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./obs.home.nix
  ```,
  gui_apps(m, u),
  home.programs.obs-studio.enable(m, u) = true,
  pkgs.obs-studio-plugins.input-overlay in home.programs.obs-studio.plugins(m, u)
}
share_hands(m, u) <= { obs(m, u), showmethekey(m, u) }
showmethekey(m, u) <= {
  gui_apps(m, u),
  home.local.gui_apps.showmethekey.pkg(m, u) = pkgs.showmethekey,
  home.local.gui_apps.showmethekey.gpu(m, u) = "main"
}
