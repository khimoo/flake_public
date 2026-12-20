serve_outbound_proxy <= { expose_services, tcp_bbr }
use_outbound_proxy <= {
  @hm.unsafe ```nix
    import ./use_outbound_proxy.home.nix
  ```,
  @system.unsafe ```nix
    import ./use_outbound_proxy.nixos.nix
  ```,
  find_home_server, firefox, zen_browser
}
