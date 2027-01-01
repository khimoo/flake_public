# nixos-work-wsl: このマシンの値とアカウント。利用目的の選択は hosts/purposes.dsl。
# 会社 PC の隔離は ./isolation.nix の検査が守る。
{
  config,
  lib,
  ...
}:
let
  hermes = import ../../props/agents/hermes.nix { inherit lib; };
  local_llm = import ../../props/agents/local_llm.nix { };
in
{
  imports = [
    ./hardware.nix
    ./isolation.nix
  ];

  networking.hostName = "nixos-work-wsl";
  system.stateVersion = "26.05";

  users.users.nixos = {
    isNormalUser = true;
    description = "nixos";
  };

  home-manager.users.nixos.home.stateVersion = lib.mkDefault "26.05";

  local.hermes = {
    providers.local-qwen4 = hermes.provider_entry {
      name = "Qwen4 35B (local)";
      baseUrl = "http://127.0.0.1:${toString config.local.polystrata.port}/v1";
      models.${local_llm.model}.contextWindow = local_llm.context_length;
    };
    defaultProvider = "local-qwen4";
  };
}