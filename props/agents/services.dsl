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
local_llm(m) <= {
  nixos.unsafe(m, local_llm_gpu_layers(m)) ```nix
    import ./local_llm.nixos.nix
  ```,
  nixos.hardware.graphics.enable(m) = true,
  nixos.services.llama-cpp.enable(m) = true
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
translate_hermes(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./translate_hermes.home.nix
  ```,
  hermes_agent(m, u),
  gpu_queue(m, u)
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
