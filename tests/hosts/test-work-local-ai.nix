# The company PC with AI agents that use a model server on the same machine.
{ config, lib, ... }:
let
  hermes = import ../../props/agents/hermes.nix { inherit lib; };
  user = config.home-manager.users.nixos;
in
{
  imports = [ ../../hosts/nixos-work-wsl/isolation.nix ];
  users.users.nixos = {
    isNormalUser = true;
  };
  home-manager.users.nixos.local.llm = {
    providers.local = {
      name = "Local model";
      baseUrl = "http://127.0.0.1:11434/v1";
      models.test-model = {
        name = "Test model";
        contextWindow = 65536;
      };
    };
    rewriter = {
      url = "http://127.0.0.1:11434/v1";
      model = "test-model";
    };
  };
  local.hermes.providers = lib.mapAttrs (_: hermes.provider_entry) user.local.llm.providers;
}
