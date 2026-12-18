{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-xsaved-two-users";
  machine = "machine_nixos_gce";
  users = [
    # Web UI の名前は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人まで（目的の展開が止める）。
    {
      name = "alice";
      purposes = [
        "serve_xsaved"
        "xsaved_web_resident"
        "etc_nixos_link"
      ];
      xsaved = {
        database = "xsaved_alice";
      };
    }
    {
      name = "bob";
      purposes = [ "serve_xsaved" ];
      xsaved = {
        database = "xsaved_bob";
        web_port = 8775;
      };
    }
  ];
}
