# 機械の事実。props/ の規則はunsafe(...)の引数でこれらの値をモジュールに渡す。
# 単一母艦サービスの所在とマシン・ユーザーごとの値は hosts/purposes.dsl にある。

architecture(nixos-desktop) = "x86_64-linux"
architecture(nixos-spin713) = "x86_64-linux"
architecture(nixos-oci) = "aarch64-linux"
architecture(nixos-work-wsl) = "x86_64-linux"

build_features(nixos-desktop) = ["benchmark", "big-parallel", "kvm", "nixos-test"]

# データ用ディスクの @backup をマウントする場所。minecraft_repo は、この下の相対パス。
backup_dir(nixos-desktop) = "/mnt/backup"
data_device(nixos-desktop) = "/dev/disk/by-uuid/57ba3e14-4099-4708-a643-edfc45d3eb18"

# 計算とゲームに使う GPU（RX 6600）の PCI デバイス。cardN の番号は起動ごとに変わりうる。
# GPU Queue が VRAM の空きを読み、GameMode が性能レベルを切り替え、アプリが既定で描く。
gpu_device(nixos-desktop) = "/sys/bus/pci/devices/0000:43:00.0"
# 同じ GPU の vendor:device。DRI_PRIME に渡す。
main_gpu_id(nixos-desktop) = "1002:73ff"
# Niri が描画に使う GPU（GTX 680）。RX 6600 の VRAM と計算を AI とゲームに空ける。
# EIZO と iiyama も GTX 680 につなぐ。別の GPU につないだ画面には、Niri が毎フレームをコピーする。
# PCI の番号は、カードを足すと変わりうる。
compositor_gpu_device(nixos-desktop) = "/sys/bus/pci/devices/0000:0b:00.0"

# 内蔵の画面の接続名。タッチとペンの座標をこの出力に合わせる（iio_niri）。
internal_output(nixos-spin713) = "eDP-1"

# ペンタブレット（液タブ）の描画先の画面。ペンの座標をこの画面に合わせる（niri_tablet_output）。
# DP-2 のような接続名は GPU を足すと変わるので、niri msg outputs に出る画面の名前で書く。
tablet_output(nixos-desktop) = "PNP(ROW) AAA Unknown"

# ビルドはデスクトップに回す。このマシンは 4 スレッドで、/nix も SD カード上にある。
# デスクトップに繋がらないときに黙って手元でビルドさせず、失敗させて人が判断する（remote_build）。
local_builds(nixos-spin713) = false

mimikopi_data_subvolume(nixos-desktop) = "@mimikopi"
mimikopi_hsa_override(nixos-desktop) = "10.3.0"

minecraft_repo(nixos-desktop) = "minecraft/repo"
minecraft_remote(nixos-desktop) = "gdrive:minecraft-backups"


# hibernate の復帰元（props/hardware/power.dsl）。このディスク上のスワップはホストの hardware.nix が有効にする。
swap_device(nixos-spin713) = "/dev/disk/by-uuid/ad09652b-13f2-455f-8614-1488908f71dd"

turbo_interval_ms(nixos-desktop) = 40

# 通話のエコーキャンセラーが見るマイクのソース（call_audio）。
echo_cancel_source(nixos-desktop) = "alsa_input.usb-Kingston_HyperX_SoloCast-00.analog-stereo"
echo_cancel_source(nixos-spin713) = "alsa_input.platform-avs_dmic.19.auto.stereo-fallback"

windows_vm_domain(nixos-desktop) = "win11"
windows_vm_images_subvolume(nixos-desktop) = "@vm"