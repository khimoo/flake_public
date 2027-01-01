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
hermes_browser(m, u) <= {
  hermes_hands(m, u),
  brave(m, u),
  home.unsafe(m, u) ```nix
    import ./hermes_browser.home.nix
  ```,
  home.unsafe(service_host(hermes), service_user(hermes), m) ```nix
    import ./hermes_browser_client.home.nix
  ```
}
hermes_hands(m, u) <= {
  serve_hermes(service_host(hermes), service_user(hermes)),
  ssh_server(m),
  tailscale(m),
  nixos.unsafe(m, u) ```nix
    import ./hermes_hands.user.nix
  ```,
  nixos.unsafe(service_host(hermes), m, u) ```nix
    import ./hermes_hands.nixos.nix
  ```,
  home.unsafe(service_host(hermes), service_user(hermes), m) ```nix
    import ./hermes_hands.home.nix
  ```
}
hermes_task_briefing(m, u) <= {
  serve_hermes(m, u),
  failure_notify(m, u),
  home.unsafe(m, u, service_host(workspace)) ```nix
    import ./hermes_task_briefing.home.nix
  ```
}
hermes_task_collect(m, u) <= {
  serve_hermes(service_host(hermes), service_user(hermes)),
  ssh_route(m, u, service_host(hermes), service_user(hermes)),
  gemini_decisions(m, u),
  failure_notify(m, u),
  home.unsafe(m, u, service_host(hermes)) ```nix
    import ./hermes_task_collect.home.nix
  ```
}
hermes_watch(m, u) <= {
  serve_hermes(m, u),
  nixos.unsafe(m, u) ```nix
    import ./hermes_watch.nixos.nix
  ```
}
local_hermes(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./local_hermes.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./local_hermes.nixos.nix
  ```,
  nixos.local.hermes.mode(m) = "local_hermes",
  failure_notify(m, u),
  hermes_agent(m, u),
  pkgs.claude-code in home.home.packages(m, u)
}
local_llm(m) <= {
  nixos.unsafe(m) ```nix
    import ./local_llm.nixos.nix
  ```,
  home.unsafe(m, service_user(local_llm)) ```nix
    import ./local_llm.home.nix
  ```,
  nixos.hardware.graphics.enable(m) = true,
  account.linger(m, service_user(local_llm)) = true,
  gpu_queue(m, service_user(local_llm))
}
local_llm_wsl(m) <= {
  nixos.unsafe(m) ```nix
    import ./local_llm_wsl.nixos.nix
  ```
}
llm_router(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./llm_router.home.nix
  ```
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
  nixos.hardware.graphics.enable(m) = true,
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
  pkgs.claude-code in home.home.packages(m, u),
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
  home.unsafe(m, u) ```nix
    import ./serve_hermes.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./serve_hermes.nixos.nix
  ```,
  nixos.local.hermes.mode(m) = "serve_hermes",
  expose_services(m, u),
  failure_notify(m, u),
  hermes_agent(m, u),
  pkgs.claude-code in home.home.packages(m, u),
  secrets(m, u),
  use_local_llm(m)
}
serve_local_llm(m) <= {
  nixos.unsafe(m) ```nix
    import ./serve_local_llm.nixos.nix
  ```,
  expose_services(m, service_user(local_llm)),
  llm_router(m, service_user(local_llm)),
  local_llm(m),
  tailnet_gate(m)
}
translate_claude(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_claude.home.nix
  ```,
  claude_code(m, u),
  agent_sync(m, u),
  local_llm(m),
  plamo_server(m, u)
}
translate_desktop(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_desktop.home.nix
  ```,
  niri_config(m, u),
  plamo_server(m, u)
}
translate_hermes(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_hermes.home.nix
  ```,
  agent_sync(m, u),
  serve_hermes(m, u),
  use_local_llm(m)
}
translate_local(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_local.home.nix
  ```,
  agent_sync(m, u)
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
use_hermes(m, u) <= {
  serve_hermes(service_host(hermes), service_user(hermes)),
  ssh_route(m, u, service_host(hermes), service_user(hermes)),
  hermes_desktop(m, u),
  home.unsafe(m, u, service_host(hermes)) ```nix
    import ./use_hermes.home.nix
  ```
}
use_local_llm(m) <= {
  serve_local_llm(service_host(local_llm)),
  nixos.local.tailnet_gate.allow.local_llm(service_host(local_llm)) has m,
  nixos.unsafe(m, service_host(local_llm)) ```nix
    import ./use_local_llm.nixos.nix
  ```
}
