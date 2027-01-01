git(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./git.home.nix
  ```,
  github_git_protocol(m, u)
}
git_identity(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./git_identity.home.nix
  ```,
  git(m, u)
}
github_git_protocol(m, u) <= {
  # GitHub への push と gh が選ぶ Git プロトコルを SSH に揃える。鍵は配らない。
  # gh をパッケージだけで入れていたときと同様、HTTPS の認証設定は変更しない。
  # HTTPS の URL は clone / fetch にはそのまま使い、push のときだけ書き換える。
  home.programs.git.settings.url."git@github.com:".pushInsteadOf(m, u) = "https://github.com/",
  home.programs.git.enable(m, u) = true,
  home.programs.gh.enable(m, u) = true,
  home.programs.gh.settings.git_protocol(m, u) = "ssh",
  home.programs.gh.gitCredentialHelper.enable(m, u) = false
}
github_ssh(m) <= {
  nixos.unsafe(m) ```nix
    import ./github_ssh.nixos.nix
  ```
}
lazygit_neovim(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./lazygit_neovim.home.nix
  ```,
  git(m, u), neovim(m, u)
}
