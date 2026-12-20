shared <= {
  system.unsafe ```nix
    import ./shared.nixos.nix
  ```,
  system.test.values has "fact"
}
membership <= { "audio" in account.extraGroups }
mine <= {
  hm.unsafe ```nix
    import ./own.home.nix
  ```,
  hm.test.words has "fact"
}
