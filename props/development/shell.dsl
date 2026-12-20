nix_index <= {
  @hm.unsafe ```nix
    import ./nix_index.home.nix
  ```,
  @hm.programs.nix-index-database.comma.enable = true,
  @hm.programs.nix-index.symlinkToCacheHome = false
}
shell <= {
  @hm.unsafe ```nix
    import ./shell.home.nix
  ```,
  yazi, nix_index, github_git_protocol,
  pkgs.curl in @hm.home.packages,
  pkgs.fastfetch in @hm.home.packages,
  pkgs.python3 in @hm.home.packages,
  pkgs.fd in @hm.home.packages,
  pkgs.ripgrep in @hm.home.packages,
  pkgs.jq in @hm.home.packages,
  pkgs.xh in @hm.home.packages,
  pkgs.tdf in @hm.home.packages,
  @hm.programs.home-manager.enable = true,
  @hm.programs.bash.enable = true,
  @hm.programs.bash.historyControl = ["ignoredups", "ignorespace"],
  @hm.programs.bash.enableCompletion = true,
  @hm.programs.starship.enable = true,
  @hm.programs.fzf.enable = true,
  @hm.programs.fzf.enableBashIntegration = true,
  @hm.programs.zoxide.enable = true,
  @hm.programs.zoxide.enableBashIntegration = true,
  @hm.programs.eza.enable = true,
  @hm.programs.bat.enable = true,
  @hm.programs.bottom.enable = true
}
yazi <= {
  @hm.unsafe ```nix
    import ./yazi.home.nix
  ```,
  @hm.programs.yazi.enable = true,
  @hm.programs.yazi.enableBashIntegration = true,
  @hm.programs.yazi.shellWrapperName = "y",
  @hm.programs.yazi.initLua = "-- full-border: 全体に枠線を表示\nrequire(\"full-border\"):setup()\n\n-- git: ファイル一覧に Git 状態を表示\nrequire(\"git\"):setup()\n"
}
