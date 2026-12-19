nix_index <= {
  unsafe("nix_index.home.nix"),
  home.programs.nix-index-database.comma.enable = true,
  home.programs.nix-index.symlinkToCacheHome = false
}
shell <= {
  unsafe("shell.home.nix"),
  yazi, nix_index, github_git_protocol,
  pkgs.curl in home.home.packages,
  pkgs.fastfetch in home.home.packages,
  pkgs.python3 in home.home.packages,
  pkgs.fd in home.home.packages,
  pkgs.ripgrep in home.home.packages,
  pkgs.jq in home.home.packages,
  pkgs.xh in home.home.packages,
  pkgs.tdf in home.home.packages,
  home.programs.home-manager.enable = true,
  home.programs.bash.enable = true,
  home.programs.bash.historyControl = ["ignoredups", "ignorespace"],
  home.programs.bash.enableCompletion = true,
  home.programs.starship.enable = true,
  home.programs.fzf.enable = true,
  home.programs.fzf.enableBashIntegration = true,
  home.programs.zoxide.enable = true,
  home.programs.zoxide.enableBashIntegration = true,
  home.programs.eza.enable = true,
  home.programs.bat.enable = true,
  home.programs.bottom.enable = true
}
yazi <= {
  unsafe("yazi.home.nix"),
  home.programs.yazi.enable = true,
  home.programs.yazi.enableBashIntegration = true,
  home.programs.yazi.shellWrapperName = "y",
  home.programs.yazi.initLua = "-- full-border: 全体に枠線を表示\nrequire(\"full-border\"):setup()\n\n-- git: ファイル一覧に Git 状態を表示\nrequire(\"git\"):setup()\n"
}
