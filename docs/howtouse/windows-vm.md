# デスクトップの Windows VM

nixos-desktop 上の libvirt VM は、必要なときだけ起動し、画面はホスト側の FreeRDP で表示します。
VM 名は [hosts/facts.dsl](../../hosts/facts.dsl) の事実 `windows_vm_domain(nixos-desktop)` で、VM の永続定義はホストのファイルが読み込む [win11.nix](../../hosts/nixos-desktop/win11.nix) です。[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で、右辺に `windows_vm_gui` を挙げる利用目的（`write_doc_with_windows` と、`work_ss` の `connect_to_ss`）を選ぶと、`windows_vm_gui` が事実を渡してランチャーをユーザーの Home Manager に追加し、その規則が含める `windows_vm` が libvirtd の土台モジュールを読み込み、ユーザーが libvirtd グループに入ります。無効にするには選択からそれらの利用目的を外します。KVM の有無は評価では確かめないので、`/dev/kvm` のあるホスト（今はデスクトップ）でだけ選んでください。

`win11` の永続定義は [win11.xml](../../hosts/nixos-desktop/win11.xml) が正本です。永続設定は virt-manager だけで変更せず、この XML を変更して NixOS の構成を適用します。`nixvirt.service` は自動起動・再起動を行いません。`qemu:///system` に別の VM がある場合は、未列挙 VM の定義削除を避けるため同期前にエラーにします。適用と並行して別の VM を登録しないでください。ネットワークとストレージプールの設定は従来どおりです。qcow2、UEFI NVRAM、仮想 TPM の状態は NixVirt の管理対象外なので、復旧用には別途保管してください。

設計: [デスクトップの Windows VM の設計](../architecture/windows-vm.md)

## 使い方

[スタートメニュー](niri.md#ハブ)（`Super` 単押し）から「Windows」を起動します。
シャットダウンなどの追加操作は、`windows` か操作名で検索すると「Windows: シャットダウン」のように出ます。
VM が停止している場合は自動で起動し、RDP の応答を待ってから接続します。待機中は「Windows を起動しています」と通知が表示されます。
1 分ほど経過しても接続できない場合は、「Windows の起動に時間がかかっています」と一度だけ通知されます。なお、Windows Update を適用する起動には数分かかることがあります。
キーリングにユーザー名とパスワードを登録していれば、自動でサインインします（詳細は次の節を参照）。
tuigreet でログインしたときに oo7 の鍵束が解錠されることは、実機で確認してください。
未登録の場合は、Windows のサインイン画面でパスワードを入力してください。アカウント選択画面では「他のユーザー」を選び、メールアドレス形式のユーザー名（UPN）を入力します。

ウィンドウサイズを変更すると、Windows 側の解像度もそれに合わせて自動的に調整されます。
ホストと Windows の間では、テキストのコピー＆ペーストが共有されます。

端末から `windows-vm connect`（`connect` は省略可）を実行しても同様に動作し、こちらでは FreeRDP のログ出力を確認できます。

## パスワードを入力せずにサインインする

RDP サインインでは PIN を利用できません（[設計判断](../architecture/windows-vm.md#パスワードを-secret-service-から渡してサインインする)）。
代わりに、Windows のユーザー名とパスワードを Secret Service（oo7）に保存しておくことで、ランチャー経由で FreeRDP に渡され自動サインインが可能になります。
`vm` の値には `windows_vm_domain`（このデスクトップ環境では `win11`）を指定します。

```sh
# ユーザー名。.\AzureAD\ に続けてメールアドレス形式のユーザー名（UPN）を入力
printf '%s' '.\AzureAD\<UPN>' | nix shell nixpkgs#libsecret -c secret-tool store --label='Windows VM のユーザー名' service windows-vm vm win11 field user

# パスワード。入力を促されるので入力（画面には表示されません）
nix shell nixpkgs#libsecret -c secret-tool store --label='Windows VM のパスワード' service windows-vm vm win11 field password
```

Windows のパスワードを変更した場合は、パスワード保存コマンドを再実行して上書きしてください。
自動サインインを解除したい場合は、`nix shell nixpkgs#libsecret -c secret-tool clear service windows-vm vm win11` を実行して両方を削除します。どちらか一方でも未登録の場合、ランチャーは資格情報を渡さず、通常のサインイン画面が表示されます。

ユーザー名は先頭の `.\` まで含めて登録する必要があります。`AzureAD\<UPN>` や `<UPN>` 単体では、パスワードが合っていても Windows 側に拒否されます（[設計判断](../architecture/windows-vm.md#パスワードを-secret-service-から渡してサインインする)）。

## Super キーや Alt+Tab を Windows に送る

FreeRDP のウィンドウにフォーカスがある間は、文字入力やマウス操作は Windows 側に送信されます。
通常は Niri に設定されたショートカットをホスト側で処理します。アプリによるショートカットの抑止は `Mod+Escape` で切り替えられます。ランチャーは Wayland のショートカット抑止を Niri へ届けるため `SDL_VIDEO_DRIVER=wayland,x11` を付けて `sdl-freerdp` を起動します。
これらのキーを Windows 側へ送りたい場合は、あらかじめ「右 Alt」を単独で押してから、目的のキーを押します。右 Alt を押した後に押したキーをすべて離すまでの間、キーボード入力が Windows 側へ渡されます。
Windows の Alt+Tab を実行したい場合は、右 Alt を押して離したあと、左 Alt を押したまま Tab を押してください。左 Alt を離すまでは、Tab を複数回押しても Windows 内でウィンドウが切り替わります。
右 Alt を押したあと、他のキーを押さずにもう一度右 Alt を押せば、キー入力の転送状態を取り消せます。

なお、右 Alt 自体は Windows 側に送信されません。Windows 内で Alt を使いたい場合は左 Alt を使用してください。また、Windows 内では AltGr による文字入力は行えません。
右 Alt によるこの操作は、ホスト側のキー配列で右 Alt が AltGr として機能していることを前提としています（既定の配列は「English (intl., with AltGr dead keys)」）。ホストの `xkb_layout` や Niri の個人設定で右 Alt が AltGr にならない配列に変更すると、右 Alt を押しても何も機能しなくなります。
FreeRDP のその他のホットキーも右 Alt との組み合わせになります（例: 全画面表示は 右 Alt + Enter）。これを押すと、次に押したキーを離すまでキーボード入力が Windows 側へ渡されます。
ゲーム用の連打機能（◇ + 右 Alt でオン/オフを切り替える、右 Alt による右クリック連打）を有効にしている間は、右 Alt が連打処理に使われるため、キーを Windows に渡すことができません。◇ + 右 Alt で連打機能をオフにしてから操作してください。
この動作は、ランチャーが起動する FreeRDP にパッチを適用して実装しています（[設計判断](../architecture/windows-vm.md#キーボードを掴むのは右-alt-の直後だけにする)）。設定ファイル `~/.config/freerdp/sdl-freerdp.json` はそのユーザーが実行するすべての `sdl-freerdp` に適用されますが、パッチが適用されていない通常の `sdl-freerdp` では、右 Alt はキーボード入力を Windows とホスト のどちらで捕捉するかの切り替えスイッチとして機能します。

## 終了する

Windows のスタートメニューからシャットダウンを行います。
Windows がシャットダウンされると VM も自動で停止し、FreeRDP のウィンドウも閉じます。

FreeRDP のウィンドウだけを閉じた場合、Windows のセッションは切断された状態で稼働し続けます。ウィンドウを閉じてから 1 分ほど経っても Windows が動作している場合は、「Windows はまだ起動しています」という通知が表示されます（スタートメニューからシャットダウンした場合でも完全に停止するまで数十秒かかるため、その間は通知を待ちます）。
通知内の「シャットダウン」をクリックすると VM を停止できます。何もしなければ VM は稼働したままとなるため、再度「Windows」を起動すれば元のセッションに復帰できます。
後から停止させたい場合は、スタートメニューで「Windows: シャットダウン」を選択してください。

通知内のボタンは、クリックした時点で別の接続が開かれている場合には VM を停止せず、「Windows を停止しませんでした」と通知します。これは、過去の通知ボタンを誤ってクリックしたことで使用中の Windows を停止させてしまうのを防ぐためです。

なお、このシャットダウン処理は内部的に `virsh shutdown` を実行しており、VM の電源ボタンを押した際と同じ ACPI 信号を Windows に送信しているだけです。そのため、未保存の作業などがあると Windows が終了しない場合があります。
正常に停止しない場合は、スタートメニューの「Windows: SPICE で開く」から Windows の画面状態を確認してください。

Windows を動かしたままホストをシャットダウンまたは再起動すると、ホストが Windows に同じ ACPI 信号を送り、Windows が終了するのを最大 300 秒待ちます。Windows の状態は保存されないため、未保存の作業はホストを止める前に保存してください。
ホストの起動後に Windows は自動では起動しないので、使うときに「Windows」を開きます。

## USB 機器を Windows に接続する

Windows の起動中に、スタートメニューで `usb` を検索し、「Windows: USB 機器」を選択します（端末では `windows-vm usb`）。
一覧の「接続先」が、その機器を今使っている側です。機器を選んで OK を押すと、ホストと Windows の間で接続先が切り替わります。RDP で接続したまま操作できます。

- Windows に接続している間、その機器はホストから使えません。もう一度選ぶか、Windows をシャットダウンするとホストに戻ります。
- 抜き差ししたときと、Windows を起動し直したときは、もう一度選んでください。使用中に自分で再接続する機器も同じです。
- USB メモリや外付けディスクは、ホストでアンマウントしてから接続してください。マウントしたままでは接続しません。ホストに戻す前には、Windows で「ハードウェアの安全な取り外し」を行ってください。
- キーボードとマウスは、接続する前に確認画面が出ます。ホストを操作する手段が残ることを確かめてください。
- ハブと Bluetooth アダプターは一覧に出ません。

## 会社 PC とのクリップボード共有について

VM 内の MotionPro から会社の PC へ RDP 接続している場合、クリップボードの共有は機能しません。
会社 PC 側ではクリップボードを受け付ける設定になっていますが、MotionPro が mstsc に渡す接続設定またはゲートウェイ側で制限されています。
会社の管理ポリシーによる設定であるため、手元での回避対応は行いません。

## 会社 PC への接続だけをスマホのテザリング経由にする

`work_ss`（`connect_to_ss`）が有効なホストでは、名前が `tethering-` で始まる NetworkManager プロファイルが接続されると、`/etc/work-vpn-hosts` に書かれた接続先（ホスト名または IPv4 アドレス）宛ての通信だけを自動的にテザリング側へ向けます（[設計判断](../architecture/windows-vm.md#会社-vpn-の通信だけをテザリングへ流す)）。

### 初回セットアップ

1. `/etc/work-vpn-hosts` に MotionPro の接続先ホスト名（または IPv4 アドレス）を 1 行ずつ書きます（`#` 以降はコメント）。
   ```sh
   printf '%s\n' '<接続先ホスト名>' | sudo tee /etc/work-vpn-hosts >/dev/null
   ```
2. 通常通信がテザリングに漏れない設定で `tethering-` 始まりのプロファイルを作成します（Wi-Fi テザリングの例）。
   ```sh
   nmcli connection add type wifi ifname wlp6s0 con-name tethering-wifi ssid '<スマホのSSID>' \
     wifi-sec.key-mgmt wpa-psk \
     ipv4.method auto ipv4.never-default yes ipv6.method disabled
   nmcli --ask connection up tethering-wifi
   ```
   同じ SSID の通常プロファイルが別にある場合は、自動で割り込まれないよう `nmcli connection modify '<通常プロファイル名>' connection.autoconnect no` を設定しておきます。

### 普段の使い方と確認

- スマホ側でテザリングをオンにすると、`tethering-wifi` が自動で接続し、`/etc/work-vpn-hosts` の宛先だけに `/32` ルートが張られます。すでに MotionPro が接続済みの場合は、MotionPro のトグルを一度オフ→オンにして張り直します。
- 終了時はスマホ側のテザリングをオフにするだけでルートも自動削除され、元の有線回線へ戻ります。
- 経路の確認:
  ```sh
  ip route get 1.1.1.1            # 通常通信は enp5s0 のまま
  ip route get <接続先IP>         # 会社 VPN 宛てだけ wlp6s0（テザリング側）
  ```

## VM を再作成した場合の設定

Windows 側で以下の 2 点を設定します。

1. 「設定」→「システム」→「リモート デスクトップ」を有効にする。
2. 同画面の有効化スイッチ横を展開し、「ネットワーク レベル認証（NLA）」を必須とするチェックを外す。

NLA を無効化する理由については、[設計判断](../architecture/windows-vm.md#nla-を切る) を参照してください。
VM 名の変更は NixVirt が定義の削除と再登録として扱うため、XML の名前だけを書き換えないでください。必要な場合は移行手順を決め、ホスト側の `windows_vm_domain` と NixVirt の事前チェックも合わせて更新してください。

## トラブルシューティング

「Windows に接続できません」と通知された場合、タイムアウト時間（既定は 600 秒）内に RDP の応答がありませんでした。
起動に時間がかかっている場合は、スタートメニューの「Windows: SPICE で開く」で画面の進捗を確認し、起動が完了してから再度接続してください。毎回タイムアウトする場合は、`windows_vm_boot_timeout` の値を延ばします。
Windows 側のリモートデスクトップ機能が無効になっている場合も、同様の通知が表示されます。

「Windows は起動待機中または接続中です」と通知された場合は、別で開いた「Windows」がすでに起動待機中か接続中であることを示しています。

「Windows が停止しました」と通知された場合は、接続待機中に VM が停止してしまったことを示します。再度「Windows」を開くと再起動します。

「windows-vm の実行に失敗しました」と通知された場合は、端末から `windows-vm connect` を実行してエラー出力を確認してください。

自動サインイン時に「ユーザー名またはパスワードが正しくありません」と表示された場合は、キーリングの登録内容を確認してください。
ユーザー名が `.\AzureAD\<UPN>` の形式になっているか、パスワードに誤りがないかを確認します。
以下のコマンドを実行してパスワードを入力すると、キーリングの内容と一致しているかどうかを確認できます。

```sh
nix shell nixpkgs#libsecret -c bash -c 'read -rsp "Password: " p; echo; [ "$p" = "$(secret-tool lookup service windows-vm vm win11 field password)" ] && echo 一致 || echo 不一致'
```
