# libvirt の Windows VM を使うときだけ起動し、FreeRDP で表示する。
# 使い方は docs/howtouse/windows-vm.md、設計判断は docs/architecture/windows-vm.md。

domain=$WINDOWS_VM_DOMAIN
boot_timeout=$WINDOWS_VM_BOOT_TIMEOUT
lock=${XDG_RUNTIME_DIR:?}/windows-vm.lock
usb_devices=${WINDOWS_VM_USB_DEVICES:-/sys/bus/usb/devices}
notified=

virsh() { command virsh -c qemu:///system "$@"; }

notify() { notify-send --app-name=Windows "$@" || true; }

fail() {
  notified=1
  notify "$@"
  exit 1
}

# アプリ一覧から起動すると端末がなく、エラーの出力が見えない。想定外の失敗も通知で知らせる。
on_exit() {
  local status=$?
  if [ "$status" -ne 0 ] && [ -z "$notified" ]; then
    notify "windows-vm の実行に失敗しました" "終了コード: $status。端末から windows-vm を実行すると詳細な出力を確認できます。"
  fi
}
trap on_exit EXIT

state() { virsh domstate "$domain"; }

address() {
  local proto addr
  while read -r _ _ proto addr; do
    if [ "$proto" = ipv4 ]; then
      echo "${addr%/*}"
      return
    fi
  done < <(virsh domifaddr "$domain" --source lease)
}

reachable() {
  timeout 2 "$BASH" -c ": < /dev/tcp/$1/3389" 2>/dev/null
}

# 呼び出し元の ip に、RDP が応答したアドレスを入れる。
# Windows Update の適用中は起動に数分かかるので、1 分ほどたったら一度だけ知らせる。
# 待つ間に VM が止まったら、時間切れまで待たずに知らせる（そのままではロックを握り続ける）。
wait_for_rdp() {
  local deadline=$((SECONDS + boot_timeout)) current polls=0
  until ip=$(address) && [ -n "$ip" ] && reachable "$ip"; do
    current=$(state)
    if [ "$current" != running ]; then
      fail "Windows が停止しました" "起動待機中に VM が停止しました（VM の状態: $current）"
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      fail "Windows に接続できません" "$boot_timeout 秒待機しても RDP が応答しませんでした"
    fi
    polls=$((polls + 1))
    if [ "$polls" -eq 30 ]; then
      notify "Windows の起動に時間がかかっています" "更新プログラムを適用中の可能性があります。画面を確認するには、スタートメニューで「SPICE」を検索し、「Windows: SPICE で開く」を選択してください。"
    fi
    sleep 2
  done
}

request_shutdown() {
  local current
  current=$(state)
  if [ "$current" != running ]; then
    notify "Windows は起動していません"
    return
  fi
  virsh shutdown "$domain" >/dev/null
  notify "Windows のシャットダウンを要求しました"
}

# 通知は一覧に残るので、古い通知のボタンがあとから押されることがある。
# そのとき別の接続が開いていれば（ロックを握れなければ）止めない。
remind() {
  local action
  action=$(notify-send --app-name=Windows --action=shutdown=シャットダウン --wait \
    "Windows はまだ起動しています" "使用を終えたらシャットダウンしてください") || return 0
  [ "$action" = shutdown ] || return 0
  exec 9>"$lock"
  if flock -n 9; then
    request_shutdown
  else
    notify "Windows を停止しませんでした" "別の接続が開いています"
  fi
}

# GNOME キーリングに置いた Windows のユーザー名とパスワードを、FreeRDP の引数にして出す。
# 片方でも欠けていれば何も出さず、Windows のサインイン画面で入力する。
# FreeRDP は空の /p: でも自動サインインを試みるので、空のパスワードは渡さない。
credentials() {
  local user password
  user=$(secret-tool lookup service windows-vm vm "$domain" field user 2>/dev/null) || return 0
  password=$(secret-tool lookup service windows-vm vm "$domain" field password 2>/dev/null) || return 0
  if [ -n "$user" ] && [ -n "$password" ]; then
    printf '%s\n' "/u:$user" "/p:$password"
  fi
}

connect() {
  local current ip polls=0
  exec 9>"$lock"
  # 同じ VM に二つ目の RDP 接続を張ると一つ目が切れるので、起動を待つ間から握っておく。
  flock -n 9 || fail "Windows は起動待機中または接続中です"
  current=$(state)
  case $current in
    running) ;;
    "shut off")
      virsh start "$domain" >/dev/null
      notify "Windows を起動しています"
      ;;
    *) fail "Windows を起動できません" "VM の状態: $current" ;;
  esac
  wait_for_rdp
  # NLA は切ってある（Entra ID のアカウントでは通らない）。TLS だけで接続し、資格情報があれば自動でサインインする。
  # +sdl-allow-screensaver が無いと、SDL3 が org.freedesktop.ScreenSaver.Inhibit を握り続け、
  # 別ワークスペースに置いていてもホストの画面消灯とロックが止まる。
  # パスワードをコマンドライン（ps から読める）に載せないよう、引数はすべて標準入力から渡す。
  {
    printf '%s\n' "/v:$ip" /sec:tls /dynamic-resolution /network:lan +clipboard +sdl-allow-screensaver /cert:tofu
    credentials
  } | sdl-freerdp /args-from:stdin || true
  flock -u 9
  exec 9>&-
  # スタートメニューからシャットダウンすると FreeRDP が先に終わり、VM はその数十秒後に止まる。
  # 止まるのを待ち、それでも動いていれば止め忘れを通知する。
  current=$(state)
  while [ "$current" = running ] && [ "$polls" -lt 30 ]; do
    sleep 2
    polls=$((polls + 1))
    current=$(state)
  done
  if [ "$current" = running ]; then remind; fi
}

# VM に渡している USB 機器を「バス番号 デバイス番号」で一行ずつ出す。
attached_usb() {
  virsh dumpxml "$domain" --xpath "//devices/hostdev[@type='usb']/source/address" |
    sed -n 's/.*bus="\([0-9]*\)" device="\([0-9]*\)".*/\1 \2/p'
}

# 同じ型番の機器が複数あっても選んだ一台だけを動かせるよう、型番ではなくアドレスで指定する。
usb_hostdev() {
  virsh "$1-device" "$domain" --live <(
    printf '<hostdev mode="subsystem" type="usb" managed="yes"><source><address bus="%s" device="%s"/></source></hostdev>\n' "$2" "$3"
  ) >/dev/null
}

usb_attribute() { cat "$1/$2" 2>/dev/null || true; }

usb_address() { echo "$(cat "$1/busnum") $(cat "$1/devnum")"; }

usb_name() {
  local product
  product=$(usb_attribute "$1" product)
  echo "${product:-名称不明} ($(cat "$1/idVendor"):$(cat "$1/idProduct"))"
}

# ハブ（09）と Bluetooth などの無線アダプター（e0）は、つながる機器ごとホストから外れるので除く。
usb_candidates() {
  local device
  for device in "$usb_devices"/*; do
    [ -f "$device/idVendor" ] || continue
    case $(cat "$device/bDeviceClass") in
      09 | e0) ;;
      *) echo "$device" ;;
    esac
  done
}

usb_is_mounted() {
  local disk
  while read -r disk; do
    if [ -n "$(lsblk -nro MOUNTPOINTS "/dev/$disk" | tr -d '[:space:]')" ]; then return 0; fi
  done < <(find "$1/" -path '*/block/*' -prune -printf '%f\n')
  return 1
}

# インターフェースの 03/01/01 はキーボード、03/01/02 はマウス（USB HID のブートプロトコル）。
usb_is_input() {
  local interface
  for interface in "$1"/*:*; do
    case $(usb_attribute "$interface" bInterfaceClass)$(usb_attribute "$interface" bInterfaceSubClass)$(usb_attribute "$interface" bInterfaceProtocol) in
      030101 | 030102) return 0 ;;
    esac
  done
  return 1
}

# 抜いた機器の割り当ては VM に残り、仮想 USB ポートを塞ぎ続けるので外す。
release_unplugged_usb() {
  local present device bus number
  present=$(for device in "$usb_devices"/*; do
    if [ -f "$device/busnum" ]; then usb_address "$device"; fi
  done)
  while read -r bus number; do
    if ! grep -qxF "$bus $number" <<<"$present"; then usb_hostdev detach "$bus" "$number"; fi
  done < <(attached_usb)
}

usb() {
  local attached device name owner bus number rows=()
  [ "$(state)" = running ] || fail "Windows は起動していません" "USB 機器は Windows の起動後に接続できます"
  release_unplugged_usb
  attached=$(attached_usb)
  while read -r device; do
    owner=ホスト
    if grep -qxF "$(usb_address "$device")" <<<"$attached"; then owner=Windows; fi
    rows+=("$device" "$owner" "$(usb_name "$device")")
  done < <(usb_candidates)
  [ "${#rows[@]}" -gt 0 ] || fail "接続できる USB 機器がありません"
  device=$(zenity --list --title="Windows の USB 機器" --text="選んだ機器の接続先を切り替えます" \
    --width=560 --height=400 --column=ID --column=接続先 --column=機器 \
    --hide-column=1 --print-column=1 "${rows[@]}") || return 0
  [ -n "$device" ] || return 0
  # 一覧を開いている間に抜かれていることがある。
  [ -f "$device/idVendor" ] || fail "USB 機器が見つかりません" "接続を確認して、もう一度選択してください"

  name=$(usb_name "$device")
  read -r bus number <<<"$(usb_address "$device")"
  if attached_usb | grep -xF "$bus $number" >/dev/null; then
    usb_hostdev detach "$bus" "$number" || fail "USB 機器をホストに戻せません" "$name"
    notify "USB 機器をホストに戻しました" "$name"
    return
  fi
  # マウントしたまま渡すと、ホストと Windows の両方が書き込んでファイルシステムが壊れる。
  if usb_is_mounted "$device"; then
    fail "USB 機器はホストで使用中です" "$name をアンマウントしてから、もう一度選択してください"
  fi
  if usb_is_input "$device"; then
    zenity --question --title="Windows の USB 機器" --no-markup \
      --text="$name はキーボードまたはマウスです。接続中はホストで使えなくなります。Windows に接続しますか？" || return 0
  fi
  usb_hostdev attach "$bus" "$number" || fail "USB 機器を Windows に接続できません" "$name"
  notify "USB 機器を Windows に接続しました" "$name"
}

case ${1-connect} in
  connect) connect ;;
  shutdown) request_shutdown ;;
  usb) usb ;;
  console) exec virt-manager --connect qemu:///system --show-domain-console "$domain" ;;
  *)
    notified=1
    echo "usage: windows-vm [connect|shutdown|usb|console]" >&2
    exit 2
    ;;
esac
