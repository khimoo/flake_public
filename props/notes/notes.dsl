follow_communities(m, u) <= { slack(m, u), use_ai_agents(m, u) }
grow_notes(m, u) <= { web_browsing(m, u), memex(m, u), obsidian(m, u), shell(m, u), git(m, u), daily_editing(m, u), lazygit_neovim(m, u), use_ai_agents(m, u) }
memex(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./memex.home.nix
  ```,
  private_repos(m, u), dotfiles_mode(m, u),
  home.services.memex.enable(m, u) = true,
  home.services.memex.initializeVault(m, u) = false
}
obsidian(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./obsidian.home.nix
  ```,
  memex(m, u), gui_apps(m, u)
}
read_materials(m, u) <= {
  sns_block(m), use_ai_agents(m, u), gui_apps(m, u),
  home.programs.anki.enable(m, u) = true,
  home.programs.anki.language(m, u) = "ja_JP",
  home.local.gui_apps.xournalpp.pkg(m, u) = pkgs.xournalpp,
  home.local.gui_apps.xournalpp.gpu(m, u) = "main",
  home.local.gui_apps.pdfarranger.pkg(m, u) = pkgs.pdfarranger,
  home.local.gui_apps.pdfarranger.gpu(m, u) = "main",
  home.local.gui_apps.foliate.pkg(m, u) = pkgs.foliate,
  home.local.gui_apps.foliate.gpu(m, u) = "main",
  # 文書は zathura で開く。zathura はプラグインごとに .desktop を持つため、形式ごとにエントリを分ける。
  # プラグインが宣言する EPUB は Foliate に、ZIP・TAR・フォルダは他のアプリに任せるため既定にしない。
  home.local.gui_apps.zathura_pdf.pkg(m, u) = pkgs.zathura,
  home.local.gui_apps.zathura_pdf.gpu(m, u) = "main",
  home.local.gui_apps.zathura_pdf.desktop(m, u) = "org.pwmt.zathura-pdf-mupdf.desktop",
  home.local.gui_apps.zathura_pdf.mime(m, u) = [
    "application/pdf"
    "application/oxps"
    "image/svg+xml"
    "image/jpeg"
    "image/png"
    "image/bmp"
    "image/x-bmp"
    "image/tiff"
    "image/tiff-fx"
  ],
  home.local.gui_apps.zathura_djvu.pkg(m, u) = pkgs.zathura,
  home.local.gui_apps.zathura_djvu.gpu(m, u) = "main",
  home.local.gui_apps.zathura_djvu.desktop(m, u) = "org.pwmt.zathura-djvu.desktop",
  home.local.gui_apps.zathura_djvu.mime(m, u) = ["image/vnd.djvu", "image/vnd.djvu+multipage"],
  home.local.gui_apps.zathura_ps.pkg(m, u) = pkgs.zathura,
  home.local.gui_apps.zathura_ps.gpu(m, u) = "main",
  home.local.gui_apps.zathura_ps.desktop(m, u) = "org.pwmt.zathura-ps.desktop",
  home.local.gui_apps.zathura_ps.mime(m, u) = [
    "application/postscript"
    "application/eps"
    "application/x-eps"
    "image/eps"
    "image/x-eps"
  ],
  home.local.gui_apps.zathura_cb.pkg(m, u) = pkgs.zathura,
  home.local.gui_apps.zathura_cb.gpu(m, u) = "main",
  home.local.gui_apps.zathura_cb.desktop(m, u) = "org.pwmt.zathura-cb.desktop",
  home.local.gui_apps.zathura_cb.mime(m, u) = [
    "application/x-cbr"
    "application/x-cbz"
    "application/x-cb7"
    "application/x-cbt"
  ]
}
