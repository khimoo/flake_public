nix_index(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nix_index.home.nix
  ```,
  home.programs.nix-index-database.comma.enable(m, u) = true,
  home.programs.nix-index.symlinkToCacheHome(m, u) = false
}
shell(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./shell.home.nix
  ```,
  yazi(m, u), nix_index(m, u), github_git_protocol(m, u),
  pkgs.curl in home.home.packages(m, u),
  pkgs.fastfetch in home.home.packages(m, u),
  pkgs.python3 in home.home.packages(m, u),
  pkgs.fd in home.home.packages(m, u),
  pkgs.ripgrep in home.home.packages(m, u),
  pkgs.jq in home.home.packages(m, u),
  pkgs.xh in home.home.packages(m, u),
  pkgs.tdf in home.home.packages(m, u),
  home.programs.home-manager.enable(m, u) = true,
  home.programs.bash.enable(m, u) = true,
  home.programs.bash.historyControl(m, u) = ["ignoredups", "ignorespace"],
  home.programs.bash.enableCompletion(m, u) = true,
  home.programs.starship.enable(m, u) = true,
  home.programs.fzf.enable(m, u) = true,
  home.programs.fzf.enableBashIntegration(m, u) = true,
  home.programs.zoxide.enable(m, u) = true,
  home.programs.zoxide.enableBashIntegration(m, u) = true,
  home.programs.eza.enable(m, u) = true,
  home.programs.bat.enable(m, u) = true,
  home.programs.bottom.enable(m, u) = true
}
yazi(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./yazi.home.nix
  ```,
  home.programs.yazi.enable(m, u) = true,
  home.programs.yazi.enableBashIntegration(m, u) = true,
  home.programs.yazi.shellWrapperName(m, u) = "y",
  home.programs.yazi.initLua(m, u) = "-- full-border: 全体に枠線を表示\nrequire(\"full-border\"):setup()\n\n-- git: ファイル一覧に Git 状態を表示\nrequire(\"git\"):setup()\n"
}
