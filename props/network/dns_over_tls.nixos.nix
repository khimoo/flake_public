# 手段: 外部の名前を DNS over TLS で引く。tailnet の名前は tailscaled、.local は Avahi が引き続き受け持つ
# （docs/architecture/tailscale.md の「DNS over TLS を使うホストでは systemd-resolved が振り分ける」）。
{
  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNS = [
        "1.1.1.1#cloudflare-dns.com"
        "1.0.0.1#cloudflare-dns.com"
        "8.8.8.8#dns.google"
        "8.8.4.4#dns.google"
      ];
      # これがないと、DHCP で配られた DNS サーバにも外部の名前を問い合わせる。
      Domains = [ "~." ];
      DNSOverTLS = true;
      # .local は Avahi が引く。両方が mDNS を使うと、ポート 5353 を取り合う。
      MulticastDNS = false;
      LLMNR = false;
    };
  };
  # ルーターは DoT に応じない。LAN の逆引きなど、ルーターに振り分けられる問い合わせだけは平文で送る。
  networking.networkmanager.connectionConfig."connection.dns-over-tls" = 0;
}
