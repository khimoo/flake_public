font_preference(monospace) <= {
  home.fonts.fontconfig.enable = true,
  home.fonts.fontconfig.defaultFonts.sansSerif = ["IBM Plex Sans JP", "Noto Sans CJK JP"],
  home.fonts.fontconfig.defaultFonts.serif = ["IBM Plex Serif", "Noto Serif CJK JP"],
  home.fonts.fontconfig.defaultFonts.monospace = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  home.fonts.fontconfig.defaultFonts.emoji = ["Noto Color Emoji"]
}
fonts <= { unsafe("fonts.nix"), font_preference("PlemolJP Console NF") }
gui <= {
  unsafe("gui.nix"),
  kitty, fonts,
  home.home.sessionVariables.TERMINAL_TRANSPARENT = "1"
}
gui_apps <= { unsafe("gui_apps.nix"), gui }
kitty <= { unsafe("kitty.nix"), dotfiles_mode, fonts, pkgs.kitty in home.home.packages }
