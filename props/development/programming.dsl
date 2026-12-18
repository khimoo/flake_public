build_slice <= {
  unsafe("build_slice.nix"),
  rust,
  home.systemd.user.slices.build.Unit.Description = "Background builds",
  home.systemd.user.slices.build.Slice.CPUWeight = 10,
  home.systemd.user.slices.build.Slice.MemoryHigh = "70%",
  home.home.sessionVariables.CARGO_CACHE_RUSTC_INFO = "0"
}
cargo_remote_run <= { unsafe("cargo_remote_run.nix"), find_home_server }
dev_tools <= {
  unsafe("dev_tools.nix"),
  rust,
  pkgs.tree in home.home.packages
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
  unsafe("programming.nix"),
  web_browsing,
  shell,
  git,
  daily_editing,
  dev_tools,
  use_ai_agents,
  build_slice,
  sccache
}
programming_without_ai <= { unsafe("programming_without_ai.nix"), gui_apps, web_browsing, shell, git, daily_editing, dev_tools, use_uv }
rust <= { unsafe("rust.nix") }
sccache <= { unsafe("sccache.nix"), build_slice }
use_uv <= {
  unsafe("use_uv.nix"),
  nix_ld,
  home.programs.uv.enable = true,
  home.programs.uv.settings.python-preference = "only-managed"
}
