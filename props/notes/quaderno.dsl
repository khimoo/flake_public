quaderno <= {
  hm.unsafe ```nix
    import ./quaderno.home.nix
  ```,
  failure_notify
}
quaderno_exchange <= {
  hm.unsafe ```nix
    import ./quaderno_exchange.home.nix
  ```,
  quaderno
}
serve_quaderno_archive <= {
  hm.unsafe ```nix
    import ./serve_quaderno_archive.home.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "serve_quaderno_archive" ./serve_quaderno_archive.user.nix
  ```,
  backup_storage, ssh_server
}
use_quaderno_archive <= {
  hm.unsafe ```nix
    import ./use_quaderno_archive.home.nix
  ```,
  quaderno, find_home_server
}
