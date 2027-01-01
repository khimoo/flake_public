compressed_swap(m) <= {
  nixos.zramSwap.enable(m) = true,
  nixos.zramSwap.memoryPercent(m) = 100,
  # ZRAM はランダム読み出しが速いので、1 ページずつ展開する（page-cluster=0）。実行ファイルのキャッシュを捨てて
  # 遅いディスクから読み直すより、使っていないメモリを ZRAM に圧縮する方を優先する（swappiness=180）。
  nixos.boot.kernel.sysctl."vm.page-cluster"(m) = 0,
  nixos.boot.kernel.sysctl."vm.swappiness"(m) = 180
}
hibernate(m) <= {
  nixos.boot.resumeDevice(m) = swap_device(m)
}
suspend_then_hibernate(m) <= {
  nixos.services.logind.settings.Login.HandleLidSwitch(m) = "suspend-then-hibernate",
  nixos.services.logind.settings.Login.HandleLidSwitchDocked(m) = "suspend",
  nixos.services.logind.settings.Login.HandleLidSwitchExternalPower(m) = "ignore",
  nixos.systemd.sleep.settings.Sleep.HibernateDelaySec(m) = "10m",
  hibernate(m)
}
thermal_management(m) <= {
  nixos.services.thermald.enable(m) = true
}
