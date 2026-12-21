personal_files(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./personal_files.home.nix
  ```,
  private_repos(m, u), git_identity(m, u), github_ssh(m), authorize_lan_key(m, u)
}
private_repos(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./private_repos.home.nix
  ```,
  secrets(m, u)
}
secrets(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./secrets.home.nix
  ```
}
