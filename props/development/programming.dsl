build_slice(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./build_slice.home.nix
  ```,
  rust(m, u),
  home.systemd.user.slices.build.Unit.Description(m, u) = "Background builds",
  home.systemd.user.slices.build.Slice.CPUWeight(m, u) = 10,
  home.systemd.user.slices.build.Slice.MemoryHigh(m, u) = "70%",
  home.home.sessionVariables.CARGO_CACHE_RUSTC_INFO(m, u) = "0"
}
cargo_remote_run(m, u) <= {
  serve_workspace(service_host(workspace), service_user(workspace)),
  ssh_route(m, u, service_host(workspace), service_user(workspace)),
  home.unsafe(m, u, service_host(workspace)) ```nix
    import ./cargo_remote_run.home.nix
  ```
}
dev_tools(m, u) <= {
  rust(m, u),
  pkgs.tree in home.home.packages(m, u)
}
program_on_home_server(m, u) <= {
  programming(m, u),
  sshfs_editing(m, u),
  cargo_remote_run(m, u),
  direnv_on_sshfs(m, u),
  tinymist_on_sshfs(m, u),
  agent_offload_notes(m, u)
}
programming(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./programming.home.nix
  ```,
  web_browsing(m, u),
  shell(m, u),
  git(m, u),
  daily_editing(m, u),
  lazygit_neovim(m, u),
  dev_tools(m, u),
  use_ai_agents(m, u),
  build_slice(m, u),
  sccache(m, u)
}
programming_without_ai(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./programming_without_ai.home.nix
  ```,
  gui_apps(m, u), web_browsing(m, u), shell(m, u), git(m, u), daily_editing(m, u), lazygit_neovim(m, u), dev_tools(m, u), use_uv(m, u)
}
rust(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./rust.home.nix
  ```
}
sccache(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./sccache.home.nix
  ```,
  build_slice(m, u)
}
use_uv(m, u) <= {
  nix_ld(m),
  home.programs.uv.enable(m, u) = true,
  home.programs.uv.settings.python-preference(m, u) = "only-managed"
}
