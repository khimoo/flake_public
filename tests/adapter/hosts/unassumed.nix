{ framework }:
framework.host {
  props = [ ../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  machine = "bare";
  users = [
    {
      name = "test";
      purposes = [ "needs_fact" ];
    }
  ];
}
