git <= {
  @hm.unsafe ```nix
    import ./git.home.nix
  ```,
  github_git_protocol
}
git_identity <= {
  @hm.unsafe ```nix
    import ./git_identity.home.nix
  ```,
  git
}
github_git_protocol <= {
  @hm.unsafe ```nix
    import ./github_git_protocol.home.nix
  ```,
  @hm.programs.git.enable = true,
  @hm.programs.gh.enable = true,
  @hm.programs.gh.settings.git_protocol = "ssh",
  @hm.programs.gh.gitCredentialHelper.enable = false
}
github_ssh <= {
  @system.unsafe ```nix
    import ./github_ssh.nixos.nix
  ```
}
