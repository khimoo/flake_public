dns_over_tls(m) <= {
  # 外部の名前を DNS over TLS で引く。tailnet の名前は tailscaled、.local は Avahi が引き続き受け持つ
  # （docs/architecture/tailscale.md の「DNS over TLS を使うホストでは systemd-resolved が振り分ける」）。
  nixos.services.resolved.enable(m) = true,
  nixos.services.resolved.settings.Resolve.DNS(m) = [
    "1.1.1.1#cloudflare-dns.com"
    "1.0.0.1#cloudflare-dns.com"
    "8.8.8.8#dns.google"
    "8.8.4.4#dns.google"
  ],
  # これがないと、DHCP で配られた DNS サーバにも外部の名前を問い合わせる。
  nixos.services.resolved.settings.Resolve.Domains(m) = ["~."],
  nixos.services.resolved.settings.Resolve.DNSOverTLS(m) = true,
  # .local は Avahi が引く。両方が mDNS を使うと、ポート 5353 を取り合う。
  nixos.services.resolved.settings.Resolve.MulticastDNS(m) = false,
  nixos.services.resolved.settings.Resolve.LLMNR(m) = false,
  # ルーターは DoT に応じない。LAN の逆引きなど、ルーターに振り分けられる問い合わせだけは平文で送る。
  nixos.networking.networkmanager.connectionConfig."connection.dns-over-tls"(m) = 0
}
network_manager(m) <= {
  nixos.networking.networkmanager.enable(m) = true
}
sns_block(m) <= {
  nixos.networking.extraHosts(m) = ""
}
tcp_bbr(m) <= {
  # パケットの損失が多い回線でも送信の速度を落としにくい輻輳制御（BBR）を使う。効くのは、このホストが送る側の TCP だけ。
  "tcp_bbr" in nixos.boot.kernelModules(m),
  nixos.boot.kernel.sysctl."net.core.default_qdisc"(m) = "fq",
  nixos.boot.kernel.sysctl."net.ipv4.tcp_congestion_control"(m) = "bbr",
  # PPPoE で MTU が小さいうえに ICMP が届かない経路では、大きいパケットが黙って捨てられる。止まったら小さくして送り直す。
  nixos.boot.kernel.sysctl."net.ipv4.tcp_mtu_probing"(m) = 1
}
