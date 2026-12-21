{
  modules = [
    ./hardware.nix
    ./isolation.nix
  ];
  hostname = "nixos-work-wsl";
  system = "x86_64-linux";
  kind = "nixos";
  state_version = "26.05";
  users = {
    nixos = { };
  };
}
