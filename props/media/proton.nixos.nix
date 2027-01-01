# 手段: Windows のゲームを Proton で動かす（Steam と Heroic）。
# 32bit のゲームの音は proton の規則で有効にする。pipewire の規則に置くと、ゲームをしないホストにも 32bit 版の PipeWire が入る。
{
  # Proton の NT 同期プリミティブをカーネル側で処理し、CPU オーバーヘッドを減らす。
  # extraRules は 99-local.rules に入り 73-seat-late.rules の uaccess より後に評価されるため、MODE="0666" で許可する。
  boot.kernelModules = [ "ntsync" ];
  services.udev.extraRules = ''
    KERNEL=="ntsync", MODE="0666"
  '';
}
