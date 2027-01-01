antigravity_cli(m, u) <= {
  llm_agents(m, u),
  pkgs.antigravity-cli in home.home.packages(m, u)
}
claude_code(m, u) <= {
  llm_agents(m, u), claude_history(m, u), graphify(m, u), skill_pdf(m, u), plugin_claude_video(m, u), antigravity_cli(m, u),
  pkgs.claude-code in home.home.packages(m, u)
}
claude_history(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./claude_history.home.nix
  ```
}
codex(m, u) <= {
  llm_agents(m, u), codex_policy(m), graphify(m, u), happy(m, u),
  pkgs.codex in home.home.packages(m, u)
}
graphify(m, u) <= {
  pkgs.graphify in home.home.packages(m, u)
}
happy(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./happy.home.nix
  ```
}
hermes_agent(m, u) <= {
  llm_agents(m, u),
  pkgs.hermes-agent in home.home.packages(m, u)
}
hermes_desktop(m, u) <= {
  gui_apps(m, u), llm_agents(m, u),
  home.local.gui_apps.hermes_desktop.pkg(m, u) = pkgs.hermes-desktop,
  home.local.gui_apps.hermes_desktop.gpu(m, u) = "compositor",
  home.local.gui_apps.hermes_desktop.bin(m, u) = "hermes-desktop",
  home.local.gui_apps.hermes_desktop.desktop(m, u) = "hermes-desktop.desktop",
  home.local.gui_apps.hermes_desktop.mime(m, u) = ["x-scheme-handler/hermes"],
  home.local.gui_apps.hermes_desktop.wayland(m, u) = true
}
plugin_claude_video(m, u) <= {
  pkgs.yt-dlp in home.home.packages(m, u),
  pkgs.ffmpeg in home.home.packages(m, u)
}
skill_pdf(m, u) <= {
  pkgs.poppler-utils in home.home.packages(m, u)
}
t3code_standalone(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./t3code_standalone.home.nix
  ```,
  claude_code(m, u), codex(m, u), agent_links(m, u), agent_sync(m, u),
  pkgs.t3code in home.home.packages(m, u)
}
t3code(m, u) <= {
  t3code_standalone(m, u),
  use_local_llm(m),
  home.unsafe(m, u) ```nix
    import ./t3code.home.nix
  ```
}
t3code_desktop(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./t3code_desktop.home.nix
  ```,
  gui_apps(m, u), llm_agents(m, u), t3code_standalone(m, u),
  home.local.gui_apps.t3code_desktop.pkg(m, u) = pkgs.t3code-desktop,
  home.local.gui_apps.t3code_desktop.gpu(m, u) = "compositor",
  home.local.gui_apps.t3code_desktop.bin(m, u) = "t3code-desktop",
  home.local.gui_apps.t3code_desktop.desktop(m, u) = "t3code.desktop",
  home.local.gui_apps.t3code_desktop.mime(m, u) = ["x-scheme-handler/t3code"],
  home.local.gui_apps.t3code_desktop.wayland(m, u) = true
}
