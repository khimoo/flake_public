shared(m) <= {
  nixos.unsafe(m) ```nix
    import ./shared.nixos.nix
  ```,
  nixos.test.values(m) has "fact"
}
membership(m, u) <= { "audio" in account.extraGroups(m, u) }
mine(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./own.home.nix
  ```,
  home.test.words(m, u) has "fact"
}
per_account(m, u) <= {
  nixos.unsafe(m, u) ```nix
    import ./per_account.user.nix
  ```
}
