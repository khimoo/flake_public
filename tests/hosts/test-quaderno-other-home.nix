{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  quaderno_archive = "/home/another-user/quaderno";
  users = [
    {
      name = "test";
      purposes = [
        "serve_quaderno_archive"
        "ssh_server"
      ];
    }
  ];
}
