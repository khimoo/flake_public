gemini_decisions <= {
  @hm.unsafe ```nix
    import ./gemini_decisions.home.nix
  ```
}
gh_oneshot_token <= {
  @hm.unsafe ```nix
    import ./gh_oneshot_token.home.nix
  ```,
  secrets
}
local_llm <= {
  @system.unsafe ```nix
    import ./local_llm.nixos.nix
  ```,
  @system.hardware.graphics.enable = true,
  @system.services.llama-cpp.enable = true
}
oci_agent <= {
  @hm.unsafe ```nix
    import ./oci_agent.home.nix
  ```,
  secrets
}
remote_agent_dispatch <= {
  @hm.unsafe ```nix
    import ./remote_agent_dispatch.home.nix
  ```,
  tailscale
}
serve_aiboard <= {
  @hm.unsafe ```nix
    import ./serve_aiboard.home.nix
  ```,
  @system.unsafe ```nix
    import ./serve_aiboard.user.nix
  ```,
  expose_services, hermes_agent, secrets, tailnet_gate
}
serve_alook <= {
  @hm.unsafe ```nix
    import ./serve_alook.home.nix
  ```,
  ssh_server
}
translate_hermes <= {
  @hm.unsafe ```nix
    import ./translate_hermes.home.nix
  ```,
  hermes_agent, gpu_queue
}
use_aiboard <= {
  @system.unsafe ```nix
    import ./use_aiboard.user.nix
  ```,
  find_home_server
}
use_alook <= {
  @hm.unsafe ```nix
    import ./use_alook.home.nix
  ```,
  find_home_server
}
