agent_config <= { agent_links, agent_sync }
agent_links <= { unsafe("agent_links.home.nix"), private_repos, github_ssh }
agent_offload_notes <= { unsafe("agent_offload_notes.nixos.nix"), codex_policy, find_home_server }
agent_sync <= { unsafe("agent_sync.home.nix"), agent_links, assume("linux") }
codex_policy <= { unsafe("codex_policy.nixos.nix"), assume("nixos_system") }
llm_agents <= { unsafe("llm_agents.home.nix"), unsafe("llm_agents.nixos.nix") }
use_ai_agents <= { claude_code, codex, hermes_agent, hermes_desktop, agent_config, use_alook, t3code }
