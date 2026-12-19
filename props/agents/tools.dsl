antigravity_cli <= {
  llm_agents,
  pkgs.antigravity-cli in home.home.packages,
  assume("x86_64_linux")
}
claude_code <= {
  llm_agents, claude_history, graphify, skill_pdf, plugin_claude_video, antigravity_cli,
  pkgs.claude-code in home.home.packages
}
claude_history <= { unsafe("claude_history.home.nix") }
codex <= {
  llm_agents, codex_policy, graphify, happy,
  pkgs.codex in home.home.packages
}
graphify <= {
  pkgs.graphify in home.home.packages
}
happy <= { unsafe("happy.home.nix") }
hermes_agent <= {
  llm_agents,
  pkgs.hermes-agent in home.home.packages
}
hermes_desktop <= { unsafe("hermes_desktop.home.nix"), gui_apps, llm_agents }
plugin_claude_video <= {
  pkgs.yt-dlp in home.home.packages,
  pkgs.ffmpeg in home.home.packages
}
skill_pdf <= {
  pkgs.poppler-utils in home.home.packages
}
t3code <= {
  unsafe("t3code.home.nix"),
  claude_code, codex, agent_links, agent_sync,
  pkgs.t3code in home.home.packages,
  assume("linux")
}
