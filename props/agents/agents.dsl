agent_config <= { agent_links, agent_sync }
agent_links <= { unsafe("agent_links.nix"), private_repos, github_ssh }
agent_offload_notes <= { unsafe("agent_offload_notes.nix"), codex_policy, find_home_server }
agent_sync <= { unsafe("agent_sync.nix"), agent_links }
codex_policy <= { unsafe("codex_policy.nix") }
llm_agents <= { unsafe("llm_agents.nix") }
use_ai_agents <= { claude_code, codex, hermes_agent, hermes_desktop, agent_config, use_alook, t3code }
