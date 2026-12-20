agent_config <= { agent_links, agent_sync }
agent_links <= {
  @hm.unsafe ```nix
    import ./agent_links.home.nix
  ```,
  private_repos, github_ssh
}
agent_offload_notes <= {
  @system.unsafe ```nix
    import ./agent_offload_notes.nixos.nix
  ```,
  codex_policy, find_home_server
}
agent_sync <= {
  @hm.unsafe ```nix
    import ./agent_sync.home.nix
  ```,
  agent_links
}
codex_policy <= {
  @system.unsafe ```nix
    import ./codex_policy.nixos.nix
  ```
}
llm_agents <= {
  @hm.unsafe ```nix
    import ./llm_agents.home.nix
  ```,
  @system.unsafe ```nix
    import ./llm_agents.nixos.nix
  ```
}
use_ai_agents <= { claude_code, codex, hermes_agent, hermes_desktop, agent_config, use_alook, t3code }
