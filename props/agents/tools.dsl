antigravity_cli <= {
  llm_agents,
  pkgs.antigravity-cli in @hm.home.packages
}
claude_code <= {
  llm_agents, claude_history, graphify, skill_pdf, plugin_claude_video, antigravity_cli,
  pkgs.claude-code in @hm.home.packages
}
claude_history <= {
  @hm.unsafe ```nix
    import ./claude_history.home.nix
  ```
}
codex <= {
  llm_agents, codex_policy, graphify, happy,
  pkgs.codex in @hm.home.packages
}
graphify <= {
  pkgs.graphify in @hm.home.packages
}
happy <= {
  @hm.unsafe ```nix
    import ./happy.home.nix
  ```
}
hermes_agent <= {
  llm_agents,
  pkgs.hermes-agent in @hm.home.packages
}
hermes_desktop <= {
  @hm.unsafe ```nix
    import ./hermes_desktop.home.nix
  ```,
  gui_apps, llm_agents
}
plugin_claude_video <= {
  pkgs.yt-dlp in @hm.home.packages,
  pkgs.ffmpeg in @hm.home.packages
}
skill_pdf <= {
  pkgs.poppler-utils in @hm.home.packages
}
t3code <= {
  @hm.unsafe ```nix
    import ./t3code.home.nix
  ```,
  claude_code, codex, agent_links, agent_sync,
  pkgs.t3code in @hm.home.packages
}
