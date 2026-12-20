font_preference(monospace) <= {
  @hm.fonts.fontconfig.enable = true,
  @hm.fonts.fontconfig.defaultFonts.sansSerif = ["IBM Plex Sans JP", "Noto Sans CJK JP"],
  @hm.fonts.fontconfig.defaultFonts.serif = ["IBM Plex Serif", "Noto Serif CJK JP"],
  @hm.fonts.fontconfig.defaultFonts.monospace = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  @hm.fonts.fontconfig.defaultFonts.emoji = ["Noto Color Emoji"]
}
system_font_preference(monospace) <= {
  @system.fonts.fontconfig.defaultFonts.sansSerif = ["IBM Plex Sans JP", "Noto Sans CJK JP"],
  @system.fonts.fontconfig.defaultFonts.serif = ["IBM Plex Serif", "Noto Serif CJK JP"],
  @system.fonts.fontconfig.defaultFonts.monospace = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  @system.fonts.fontconfig.defaultFonts.emoji = ["Noto Color Emoji"]
}
fonts <= { font_preference("PlemolJP Console NF") }
system_fonts <= { system_font_preference("PlemolJP Console NF") }
gui <= {
  @hm.unsafe ```nix
    import ./gui.home.nix
  ```,
  kitty, fonts,
  @hm.home.sessionVariables.TERMINAL_TRANSPARENT = "1"
}
gui_apps <= {
  @hm.unsafe ```nix
    import ./gui_apps.home.nix
  ```,
  gui
}
kitty <= {
  @hm.unsafe ```nix
    import ./kitty.home.nix
  ```,
  dotfiles_mode,
  fonts,
  pkgs.kitty in @hm.home.packages
}
