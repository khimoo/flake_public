{
  from = [ ../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  purposes = [ "shared" ];
  users.alice.purposes = [
    "shared"
    "membership"
    "mine"
    "per_account"
  ];
  users.bob.purposes = [
    "shared"
    "per_account"
  ];
}
