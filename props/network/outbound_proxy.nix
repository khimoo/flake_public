# 手段: 自分用サーバを経由して外へ出るプロキシの、クライアントの中で合わせる値（docs/architecture/home-network.md）。
# 値だけを持ち、設定は出さない。
{ lib }:
let
  loopback = "127.0.0.1";
  socksPort = 11080;
  httpPort = 11081;
  # プロキシを通さない宛先。
  # home.arpa は、/etc/hosts がこのマシン自身へ向ける Web UI の名前（tailnet_web.nix）。
  localDomains = [
    "localhost"
    "local"
    "ts.net"
    "home.arpa"
  ];
  # 問題が出た外部サイト（クラウド IP で弾かれる銀行・動画・API 等）をここへ足すと、
  # ブラウザ（PAC）・端末・nix-daemon のすべてから直結へ除外される。
  blacklistDomains = [
    "nicovideo.jp"
    "nimg.jp" # ニコニコ動画の画像とスクリプト
  ];
  domains = localDomains ++ blacklistDomains;
  networks = [
    {
      address = "127.0.0.0";
      prefix = 8;
      mask = "255.0.0.0";
    }
    {
      address = "10.0.0.0";
      prefix = 8;
      mask = "255.0.0.0";
    }
    {
      address = "172.16.0.0";
      prefix = 12;
      mask = "255.240.0.0";
    }
    {
      address = "192.168.0.0";
      prefix = 16;
      mask = "255.255.0.0";
    }
    {
      address = "100.64.0.0";
      prefix = 10;
      mask = "255.192.0.0";
    }
    {
      address = "169.254.0.0";
      prefix = 16;
      mask = "255.255.0.0";
    }
  ];
  socks = "${loopback}:${toString socksPort}";
  http = "${loopback}:${toString httpPort}";
  proxied = {
    http_proxy = "http://${http}";
    https_proxy = "http://${http}";
    no_proxy = lib.concatStringsSep "," (
      domains ++ [ "127.0.0.1" "::1" ] ++ map (n: "${n.address}/${toString n.prefix}") networks
    );
  };
in
{
  inherit socks http;
  # libcurl は http_proxy を小文字でしか読まず、大文字しか読まないプログラムもある。
  environment = proxied // lib.mapAttrs' (name: lib.nameValuePair (lib.toUpper name)) proxied;
  # isInNet に名前を渡すと、ブラウザがその場で名前を引く。IPv4 アドレスのときだけ渡す。
  pac = ''
    var domains = ${builtins.toJSON domains};
    var networks = ${
      builtins.toJSON (
        map (n: [
          n.address
          n.mask
        ]) networks
      )
    };
    function FindProxyForURL(url, host) {
      host = host.toLowerCase();
      if (isPlainHostName(host) || host.indexOf(":") >= 0) return "DIRECT";
      for (var i = 0; i < domains.length; i++)
        if (host === domains[i] || dnsDomainIs(host, "." + domains[i])) return "DIRECT";
      if (/^\d+\.\d+\.\d+\.\d+$/.test(host))
        for (var j = 0; j < networks.length; j++)
          if (isInNet(host, networks[j][0], networks[j][1])) return "DIRECT";
      return "SOCKS5 ${socks}; DIRECT";
    }
  '';
}
