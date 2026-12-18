antigravity_cli <= {
  unsafe("antigravity_cli.nix"),
  llm_agents,
  pkgs.antigravity-cli in home.home.packages
}
claude_code <= {
  unsafe("claude_code.nix"),
  llm_agents, claude_history, graphify, skill_pdf, plugin_claude_video, antigravity_cli,
  pkgs.claude-code in home.home.packages
}
claude_history <= { unsafe("claude_history.nix") }
codex <= {
  unsafe("codex.nix"),
  llm_agents, codex_policy, graphify, happy,
  pkgs.codex in home.home.packages
}
graphify <= {
  unsafe("graphify.nix"),
  pkgs.graphify in home.home.packages
}
happy <= { unsafe("happy.nix") }
hermes_agent <= {
  unsafe("hermes_agent.nix"),
  llm_agents,
  pkgs.hermes-agent in home.home.packages
}
hermes_desktop <= { unsafe("hermes_desktop.nix"), gui_apps, llm_agents }
plugin_claude_video <= {
  unsafe("plugin_claude_video.nix"),
  pkgs.yt-dlp in home.home.packages,
  pkgs.ffmpeg in home.home.packages
}
skill_pdf <= {
  unsafe("skill_pdf.nix"),
  pkgs.poppler-utils in home.home.packages
}
t3code <= {
  unsafe("t3code.nix"),
  claude_code, codex, agent_links, agent_sync,
  pkgs.t3code in home.home.packages
}
