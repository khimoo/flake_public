# 手段: パケットの損失が多い回線でも送信の速度を落としにくい輻輳制御（BBR）を使う。効くのは、このホストが送る側の TCP だけ。
{
  boot.kernelModules = [ "tcp_bbr" ];
  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    # PPPoE で MTU が小さいうえに ICMP が届かない経路では、大きいパケットが黙って捨てられる。止まったら小さくして送り直す。
    "net.ipv4.tcp_mtu_probing" = 1;
  };
}
