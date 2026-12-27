service_host(local_llm) = test-llm-server
service_user(local_llm) = alice
gpu_device(test-llm-server) = "/sys/gpu"
select {
  codex_policy(test-agents-users)
  nix_ld(test-agents-users)

  lan_ssh_key(test-agents-users, alice)
  git_identity(test-agents-users, alice)
  agent_config(test-agents-users, alice)
  etc_nixos_link(test-agents-users, alice)

  lan_ssh_key(test-agents-users, carol)
  git_identity(test-agents-users, carol)
  agent_config(test-agents-users, carol)
  t3code(test-agents-users, carol)

  git(test-agents-users, bob)
  private_repos(test-agents-users, bob)
}
