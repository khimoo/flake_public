{ framework }:
framework.host {
  props = [ ../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  users = [
    {
      name = "alice";
      purposes = [
        "shared"
        "mine"
      ];
    }
    {
      name = "bob";
      purposes = [ "shared" ];
    }
  ];
}
