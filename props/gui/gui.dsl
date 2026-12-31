font_preference(m, u, monospace) <= {
  home.fonts.fontconfig.enable(m, u) = true,
  home.fonts.fontconfig.defaultFonts.sansSerif(m, u) = ["IBM Plex Sans JP", "Noto Sans CJK JP"],
  home.fonts.fontconfig.defaultFonts.serif(m, u) = ["IBM Plex Serif", "Noto Serif CJK JP"],
  home.fonts.fontconfig.defaultFonts.monospace(m, u) = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  home.fonts.fontconfig.defaultFonts.emoji(m, u) = ["Noto Color Emoji"]
}
system_font_preference(m, monospace) <= {
  nixos.fonts.fontconfig.defaultFonts.sansSerif(m) = ["IBM Plex Sans JP", "Noto Sans CJK JP"],
  nixos.fonts.fontconfig.defaultFonts.serif(m) = ["IBM Plex Serif", "Noto Serif CJK JP"],
  nixos.fonts.fontconfig.defaultFonts.monospace(m) = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  nixos.fonts.fontconfig.defaultFonts.emoji(m) = ["Noto Color Emoji"]
}
fonts(m, u) <= { font_preference(m, u, "PlemolJP Console NF") }
system_fonts(m) <= { system_font_preference(m, "PlemolJP Console NF") }
gui(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gui.home.nix
  ```,
  kitty(m, u), fonts(m, u),
  home.home.sessionVariables.TERMINAL_TRANSPARENT(m, u) = "1"
}
gui_apps(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gui_apps.home.nix
  ```,
  gui(m, u)
}
gui_apps_use_gpu(m, u) <= {
  home.unsafe(m, u, gpu_device(m), gpu_id(m), compositor_gpu_device(m)) ```nix
    import ./gui_apps_use_gpu.home.nix
  ```,
  gui_apps(m, u), niri_config(m, u), failure_notify(m, u),
  home.programs.chromium.enable(m, u) = false,
  home.programs.vivaldi.enable(m, u) = false,
  home.programs.foliate.enable(m, u) = false
}
kitty(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./kitty.home.nix
  ```,
  dotfiles_mode(m, u),
  fonts(m, u),
  pkgs.kitty in home.home.packages(m, u)
}
kitty_scrollback(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./kitty_scrollback.home.nix
  ```,
  kitty(m, u),
  neovim(m, u)
}
wine(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./wine.home.nix
  ```,
  gui_apps(m, u)
}
