personal_files <= {
  @hm.unsafe ```nix
    import ./personal_files.home.nix
  ```,
  private_repos, git_identity, github_ssh, authorize_lan_key
}
private_repos <= {
  @hm.unsafe ```nix
    import ./private_repos.home.nix
  ```,
  secrets
}
secrets <= {
  @hm.unsafe ```nix
    import ./secrets.home.nix
  ```
}
