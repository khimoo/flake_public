# 機械の事実。props/ の規則はunsafe(...)の引数でこれらの値をモジュールに渡す。
# 単一母艦サービスの所在とマシン・ユーザーごとの値は hosts/purposes.dsl にある。

architecture(nixos-desktop) = "x86_64-linux"
architecture(nixos-spin713) = "x86_64-linux"
architecture(nixos-oci) = "aarch64-linux"
architecture(nixos-work-wsl) = "x86_64-linux"

build_features(nixos-desktop) = ["benchmark", "big-parallel", "kvm", "nixos-test"]

# データ用ディスクの @backup をマウントする場所。minecraft_repo と quaderno_archive は、この下の相対パス。
backup_dir(nixos-desktop) = "/mnt/backup"
data_device(nixos-desktop) = "/dev/disk/by-uuid/57ba3e14-4099-4708-a643-edfc45d3eb18"

# 内蔵の画面の接続名。タッチとペンの座標をこの出力に合わせる（iio_niri）。
internal_output(nixos-spin713) = "eDP-1"

# ビルドはデスクトップに回す。このマシンは 4 スレッドで、/nix も SD カード上にある。
# デスクトップに繋がらないときに黙って手元でビルドさせず、失敗させて人が判断する（remote_build）。
local_builds(nixos-spin713) = false

# local_llm が GPU に載せる層の数。RX 6600（VRAM 8GB）では 11 層で計算用の作業領域が VRAM からあふれ、
# プロンプトの処理が 5 分の 1 に落ちた（docs/howtouse/local-llm.md の「GPU に載せる層の数」）。
local_llm_gpu_layers(nixos-desktop) = 8

mimikopi_data_subvolume(nixos-desktop) = "@mimikopi"
mimikopi_hsa_override(nixos-desktop) = "10.3.0"

minecraft_repo(nixos-desktop) = "minecraft/repo"
minecraft_remote(nixos-desktop) = "gdrive:minecraft-backups"

quaderno_archive(nixos-desktop) = "quaderno"

# hibernate の復帰元（props/hardware/power.dsl）。このディスク上のスワップはホストの hardware.nix が有効にする。
swap_device(nixos-spin713) = "/dev/disk/by-uuid/ad09652b-13f2-455f-8614-1488908f71dd"

turbo_interval_ms(nixos-desktop) = 40

# 通話のエコーキャンセラーが見るマイクのソース（call_audio）。
echo_cancel_source(nixos-desktop) = "alsa_input.usb-Kingston_HyperX_SoloCast-00.analog-stereo"
echo_cancel_source(nixos-spin713) = "alsa_input.platform-avs_dmic.19.auto.stereo-fallback"

windows_vm_domain(nixos-desktop) = "win11"
windows_vm_images_subvolume(nixos-desktop) = "@vm"