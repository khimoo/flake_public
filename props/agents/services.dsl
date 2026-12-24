gemini_decisions(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gemini_decisions.home.nix
  ```
}
gh_oneshot_token(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gh_oneshot_token.home.nix
  ```,
  secrets(m, u)
}
hermes_gateway(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./hermes_gateway.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./hermes_gateway.nixos.nix
  ```,
  expose_services(m, u),
  failure_notify(m, u),
  hermes_agent(m, u),
  use_llm_router(m, u)
}
local_llm(m) <= {
  nixos.unsafe(m) ```nix
    import ./local_llm.nixos.nix
  ```,
  nixos.hardware.graphics.enable(m) = true
}
oci_agent(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./oci_agent.home.nix
  ```,
  secrets(m, u)
}
remote_agent_dispatch(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./remote_agent_dispatch.home.nix
  ```,
  tailscale(m)
}
plamo_server(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./plamo_server.home.nix
  ```,
  gpu_queue(m, u)
}
serve_aiboard(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./serve_aiboard.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./serve_aiboard.nixos.nix
  ```,
  expose_services(m, u),
  hermes_agent(m, u),
  secrets(m, u),
  tailnet_gate(m)
}
serve_alook(m, u) <= {
  expose_services(m, u),
  home.unsafe(m, u) ```nix
    import ./serve_alook.home.nix
  ```
}
serve_hermes(m, u) <= {
  expose_services(m, u),
  hermes_agent(m, u)
}
serve_llm_router(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./serve_llm_router.nixos.nix
  ```,
  t3code(m, u),
  tailnet_gate(m)
}
translate_claude(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_claude.home.nix
  ```,
  claude_code(m, u),
  agent_sync(m, u),
  plamo_server(m, u)
}
translate_desktop(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_desktop.home.nix
  ```,
  niri_config(m, u),
  plamo_server(m, u)
}
use_aiboard(m, u) <= {
  serve_aiboard(service_host(aiboard), service_user(aiboard)),
  ssh_route(m, u, service_host(aiboard), service_user(aiboard)),
  nixos.local.tailnet_gate.allow.aiboard(service_host(aiboard)) has m,
  nixos.unsafe(m, service_host(aiboard)) ```nix
    import ./use_aiboard.nixos.nix
  ```
}
use_alook(m, u) <= {
  serve_alook(service_host(alook), service_user(alook)),
  ssh_route(m, u, service_host(alook), service_user(alook)),
  home.unsafe(m, u, service_host(alook)) ```nix
    import ./use_alook.home.nix
  ```
}
use_llm_router(m, u) <= {
  serve_llm_router(service_host(llm_router), service_user(llm_router)),
  nixos.local.tailnet_gate.allow.llm_router(service_host(llm_router)) has m,
  nixos.unsafe(m, service_host(llm_router)) ```nix
    import ./use_llm_router.nixos.nix
  ```
}
use_hermes(m, u) <= {
  serve_hermes(service_host(hermes), service_user(hermes)),
  ssh_route(m, u, service_host(hermes), service_user(hermes)),
  hermes_desktop(m, u),
  home.unsafe(m, u, service_host(hermes)) ```nix
    import ./use_hermes.home.nix
  ```
}
