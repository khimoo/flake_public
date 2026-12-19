shared <= { unsafe("shared.nixos.nix"), unsafe("each.user.nix"), nixos.test.values has "fact" }
mine <= { unsafe("own.home.nix"), home.test.words has "fact" }
misnamed <= { unsafe("misnamed.nix") }
bare <= { }
fact <= { }
needs_fact <= { assume("fact") }
