build_slice <= {
  @hm.unsafe ```nix
    import ./build_slice.home.nix
  ```,
  rust,
  @hm.systemd.user.slices.build.Unit.Description = "Background builds",
  @hm.systemd.user.slices.build.Slice.CPUWeight = 10,
  @hm.systemd.user.slices.build.Slice.MemoryHigh = "70%",
  @hm.home.sessionVariables.CARGO_CACHE_RUSTC_INFO = "0"
}
cargo_remote_run <= {
  @hm.unsafe ```nix
    import ./cargo_remote_run.home.nix
  ```,
  find_home_server
}
dev_tools <= {
  rust,
  pkgs.tree in @hm.home.packages
}
program_on_home_server <= {
  programming,
  sshfs_editing,
  cargo_remote_run,
  direnv_on_sshfs,
  tinymist_on_sshfs,
  agent_offload_notes
}
programming <= {
  @hm.unsafe ```nix
    import ./programming.home.nix
  ```,
  web_browsing,
  shell,
  git,
  daily_editing,
  dev_tools,
  use_ai_agents,
  build_slice,
  sccache
}
programming_without_ai <= {
  @hm.unsafe ```nix
    import ./programming_without_ai.home.nix
  ```,
  gui_apps, web_browsing, shell, git, daily_editing, dev_tools, use_uv
}
rust <= {
  @hm.unsafe ```nix
    import ./rust.home.nix
  ```
}
sccache <= {
  @hm.unsafe ```nix
    import ./sccache.home.nix
  ```,
  build_slice
}
use_uv <= {
  nix_ld,
  @hm.programs.uv.enable = true,
  @hm.programs.uv.settings.python-preference = "only-managed"
}
