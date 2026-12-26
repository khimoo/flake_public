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
  home.unsafe(m, u) ```nix
    import ./github_git_protocol.home.nix
  ```,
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
