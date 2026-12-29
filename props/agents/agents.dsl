agent_checkout(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./agent_checkout.home.nix
  ```,
  private_repos(m, u), github_ssh(m)
}
agent_config(m, u) <= { agent_checkout(m, u), agent_links(m, u), agent_sync(m, u) }
agent_links(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./agent_links.home.nix
  ```
}
agent_offload_notes(m, u) <= {
  serve_workspace(service_host(workspace), service_user(workspace)),
  ssh_route(m, u, service_host(workspace), service_user(workspace)),
  nixos.unsafe(m, service_host(workspace)) ```nix
    import ./agent_offload_notes.nixos.nix
  ```,
  codex_policy(m)
}
agent_sync(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./agent_sync.home.nix
  ```,
  agent_links(m, u)
}
follow_agent_config(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./follow_agent_config.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./follow_agent_config.nixos.nix
  ```,
  agent_links(m, u),
  agent_sync(m, u),
  failure_notify(m, u)
}
codex_policy(m) <= {
  nixos.unsafe(m) ```nix
    import ./codex_policy.nixos.nix
  ```
}
llm_agents(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./llm_agents.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./llm_agents.nixos.nix
  ```
}
use_ai_agents(m, u) <= { claude_code(m, u), codex(m, u), hermes_agent(m, u), hermes_desktop(m, u), agent_config(m, u), use_alook(m, u), t3code(m, u), t3code_desktop(m, u) }
# 自宅のサーバ、Tailscale、秘密を使わずに動く AI エージェント。
local_ai_agents(m, u) <= {
  claude_code(m, u),
  codex(m, u),
  hermes_agent(m, u),
  hermes_desktop(m, u),
  local_hermes(m, u),
  follow_agent_config(m, u),
  t3code_standalone(m, u),
  t3code_desktop(m, u),
  # 設定 repo の roles.json は自宅のモデルを役に割り当てるので、共有しない。
  home.local.t3code.shareRolesWithRepo(m, u) = false
}
