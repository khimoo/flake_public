# ZRAM はランダム読み出しが速いので、1 ページずつ展開する（page-cluster=0）。実行ファイルのキャッシュを捨てて
# 遅いディスクから読み直すより、使っていないメモリを ZRAM に圧縮する方を優先する（swappiness=180）。
{
  boot.kernel.sysctl = {
    "vm.page-cluster" = 0;
    "vm.swappiness" = 180;
  };
}
