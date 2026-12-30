{
  imports = [ ../../hosts/nixos-work-wsl/isolation.nix ];
  users.users.nixos = {
    isNormalUser = true;
  };
  home-manager.users.nixos.local.llm.rewriter = {
    url = "http://llm.home.arpa/v1";
    model = "test-model";
  };
}
