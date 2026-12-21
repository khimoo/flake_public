serve_outbound_proxy(m, u) <= { expose_services(m, u), tcp_bbr(m) }
use_outbound_proxy(m, u) <= {
  serve_outbound_proxy(service_host(outbound_proxy), service_user(outbound_proxy)),
  ssh_route(m, u, service_host(outbound_proxy), service_user(outbound_proxy)),
  home.unsafe(m, u, service_host(outbound_proxy)) ```nix
    import ./use_outbound_proxy.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./use_outbound_proxy.nixos.nix
  ```,
  firefox(m, u),
  zen_browser(m, u)
}
