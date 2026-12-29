reading_desk(m, u) <= {
  failure_notify(m, u), gui_apps(m, u),
  home.unsafe(m, u, reading_node(m, u), reading_repository(u)) ```nix
    import ./reading.home.nix
  ```
}
reading_backup(m, u) <= {
  reading_desk(m, u),
  home.unsafe(m, u) ```nix
    { services.library-sync.dailyBackup = true; }
  ```
}

reading_in_memex(m, u) <= {
  memex(m, u), reading_desk(m, u),
  home.unsafe(m, u, attachments_repository(u), desks_repository(u)) ```nix
    import ./reading_in_memex.home.nix
  ```
}
