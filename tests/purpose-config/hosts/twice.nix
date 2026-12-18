{ framework }:
framework.host {
  props = [ ../props ];
  system = "x86_64-linux";
  users = [
    {
      name = "test";
      purposes = [
        "alpha"
        "hello"
      ];
    }
    {
      name = "other";
      purposes = [
        "alpha"
        "bye"
      ];
    }
  ];
}
