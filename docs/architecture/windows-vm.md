# デスクトップの Windows VM の設計

使い方: [デスクトップの Windows VM](../howtouse/windows-vm.md)
実装: [windows_vm.nix](../../props/windows/windows_vm.nix)、[windows_vm_gui.home.nix](../../props/windows/windows_vm_gui.home.nix)、[connect_to_ss.nixos.nix](../../props/windows/connect_to_ss.nixos.nix)、[work-vpn-tethering-route.sh](../../props/windows/work-vpn-tethering-route.sh)、[win11.nix](../../hosts/nixos-desktop/win11.nix)、[win11.xml](../../hosts/nixos-desktop/win11.xml)、[windows-vm.sh](../../props/windows/windows-vm.sh)、[freerdp-grab-once](../../props/windows/freerdp-grab-once/default.nix)

nixos-desktop の libvirt VM（`win11`）は、VM の中の MotionPro（Array Networks の SSL VPN クライアント）と mstsc で会社 PC に接続するときと、たまに Windows を使うときに起動する。
画面は SPICE ではなくホストの FreeRDP から RDP で表示し、VM は使うときだけランチャー（`windows-vm`）で起動する。
既存の VM と FreeRDP の観察は 2026-10-14 のもので、FreeRDP 3.31.1（nixpkgs の `freerdp`。`sdl-freerdp` は SDL3 のクライアント）、QEMU のマシン型 `pc-q35-9.2`、Windows 11 Education（ビルド 26200）で確かめた。

## SPICE ではなく RDP で表示する

VM のビデオは QXL で 3D アクセラレーション（`gl`）は無効、表示は SPICE（virt-manager）だった。
この経路では、VM の中のメモ帳でも打鍵が遅れ、会社 PC への RDP ではさらに遅れた。
VM の Windows でリモートデスクトップを有効にし、ホストの `sdl-freerdp` から接続すると、VM の中と会社 PC の両方で操作感がかなり改善した。
比べたのは体感で、遅延の数値は測っていない。

GPU を VM に渡す案（パススルーや Looking Glass）は、ホストの GPU が RX 6600 の一枚だけなので取れない。
SPICE と QXL の設定を調整する案は、変えられる項目が少なく、RDP に切り替えたほどの効果は見込めないので試していない。

USB リダイレクトは SPICE の機能なので、SPICE の画面は残し、USB を渡すときだけ virt-manager で開く。
SPICE と RDP を同時に接続したときの動作（RDP の接続中は SPICE 側がロック画面になり、USB はそのまま渡せる）は、Windows と SPICE の一般的な挙動からの見込みで、まだ確かめていない。

## NLA を切る

VM の Windows には Microsoft Entra ID のアカウントでサインインしている。
NLA を有効にしたままでは、FreeRDP から接続できなかった。

- ユーザー名を `\AzureAD\<UPN>` にすると、FreeRDP は UPN のドメインを Kerberos のレルムとみなして KDC を探し、`Cannot contact any KDC for realm` でタイムアウトした。
- `/auth-pkg-list:!kerberos` を足しても Kerberos を試し、最後は `ERRCONNECT_LOGON_FAILURE` で拒否された。

Microsoft の資料（[Connect to remote Microsoft Entra joined device](https://learn.microsoft.com/en-us/windows/client-management/client-tools/connect-to-remote-aadj-pc)）によると、Entra ID の認証を使わない RDP で Entra ID のアカウントを使うには、接続元と接続先が同じテナントにある必要がある。
ホストの NixOS はテナントに参加していないので、この条件を満たせない。

NLA を切り、`/sec:tls` で接続して Windows のサインイン画面からサインインすると使えた。
代償として、3389 番ポートに届く相手には、認証の前に動く RDP の処理と、サインイン画面でのパスワードの試行がさらされる。
この VM は libvirt の `default` ネットワーク（NAT）の内側にあり、外から VM への新しい接続は libvirt の NAT の規則で通らない。届くのはホスト自身（ホストで動くすべてのプロセス）と、同じ `default` ネットワークにつながるほかの VM だけなので、これを受け入れる。

同じ資料にある Entra ID の認証（mstsc の `enablerdsaadauth`、FreeRDP の `/sec:aad`）は、接続元がテナントに参加していなくても使える。
ただし接続先をホスト名で指定する必要があり、テナントの条件付きアクセスにも左右されるので、試していない。
FreeRDP の `/sec:aad` で接続できると確かめられたら、NLA を戻す。

## パスワードを Secret Service から渡してサインインする

RDP のサインインでは PIN（Windows Hello）を使えない。
上の Microsoft の資料では、Entra ID の認証を使わない RDP で Entra ID に参加した PC に使える資格情報は、パスワード、スマートカード、Windows Hello for Business の証明書信頼の三つである。最後のものは接続元も Entra ID に参加した Windows の場合に限られる。

そこで、Windows のパスワードを打つ手間をなくすため、ユーザー名とパスワードを Secret Service のログインキーリング（Niri では oo7）に置き、ランチャーが FreeRDP に渡す。
TLS で接続しているときに FreeRDP にユーザー名とパスワードの両方を渡すと、FreeRDP はクライアント情報の PDU に `INFO_AUTOLOGON` を立てて資格情報を送る（FreeRDP 3.31.1 の `libfreerdp/core/connection.c` と `info.c`）。
Windows はこれを受け取ると、サインイン画面を出さずにサインインする。

ユーザー名は `.\AzureAD\<UPN>` の形で渡す。
FreeRDP は `/u:` の値を最初の `\` で区切り、前をドメイン、後ろをユーザー名として送る（`client/common/cmdline.c` の `freerdp_parse_username_ptr`）。
2026-10-16 に試すと、`AzureAD\<UPN>`（ドメインは `AzureAD`）と `<UPN>`（ドメインは空）では、パスワードが正しくても Windows は「ユーザー名またはパスワードが正しくありません」と返した。
`.\AzureAD\<UPN>`（ドメインは `.`、ユーザー名は `AzureAD\<UPN>`）ではサインインできた。
この形は、FreeRDP の作者が NLA を切って Entra ID に参加した PC に入るときの形として勧めている（[Devolutions のフォーラム](https://forum.devolutions.net/topics/32024/how-do-you-rdplogon-to-a-azure-active-directory-aad-joined-system)）。
Windows がこの形だけを受け付ける理由は確かめていない。

Niri の Secret Service は oo7 で、ログイン時に PAM で解錠する（[Niri のセッション](niri.md#ログイン画面と共通サービスを-gnome-から外す)）。tuigreet ログインでの解錠と、SSH から起動した headless での利用可否は実機未確認。

キーリングには項目を二つ置き、属性 `service=windows-vm`、`vm=<windows_vm_domain>`、`field=user` または `field=password` で引く。
ユーザー名もキーリングに置くのは、UPN を公開している repo に書かないためである。
二つのうち片方でも引けなければ、資格情報を渡さずに今までどおりサインイン画面を出す。FreeRDP は空の `/p:` でも自動サインインを試みるので、空のパスワードも渡さない。

FreeRDP への引数は、`/args-from:stdin` で標準入力から一行ずつ渡す。
`/p:` をコマンドラインに書くと、`/proc/<pid>/cmdline` から、ほかのローカルユーザーを含めて誰でも読めるからである。

代償として、Entra ID のパスワードがホストに保存される。ログインキーリングはログインしている間ずっと開いているので、その間はこのユーザーとして動くどのプロセスからも、確認なしに Secret Service で読める。
NLA を切ったときと同じく、ホストで動くプロセスを信頼する前提で受け入れる。

Entra ID のウェブサインイン（`/sec:aad`）なら、パスワードを使わない認証も選べる。
ただし nixpkgs の FreeRDP は埋め込みのウェブ画面なしでビルドされている（`WITH_WEBVIEW=FALSE`）。そのため接続のたびに、端末に出た URL をブラウザーで開き、戻ってきた URL を貼り付ける必要がある。
前の節の制約（ホスト名で指定すること、条件付きアクセス）もあるので採らない。

パスワードが違うと、Windows は「ユーザー名またはパスワードが正しくありません」と表示する。
VM で「接続時に常にパスワードを要求する」ポリシーが有効になると、資格情報を送ってもサインイン画面が出る。2026-10-16 の時点では、自動サインインが通ったので有効になっていない。

## 使うときだけ起動する

Windows を使うのは週に数回程度で、VM は動いている間、最大 12 GiB のメモリを使う（ホストは 32 GiB）。
そのため常時起動はしない。
ランチャーは、VM が止まっていれば起動し、`virsh domifaddr --source lease` で引いた IP の 3389 番ポートが応答するまで待ってから接続する。
待つ上限の既定値は 600 秒にする。2026-10-15 に、前回のシャットダウンで予約された Windows Update を適用する起動で、VM の起動から Windows が DHCP でアドレスを求めるまで約 5 分かかり、当初の 180 秒では足りなかった。代償として、RDP が本当に応答しない場合（リモートデスクトップが無効になったなど）は、知らせるまで最大 10 分かかる。
終わるときは Windows のスタートメニューからシャットダウンし、VM ごと止める。

ホストを止めるときに VM が動いていれば、`libvirt-guests` が ACPI で Windows をシャットダウンさせ、最大 300 秒（`shutdownTimeout` の既定値）待つ（`virtualisation.libvirtd.onShutdown = "shutdown"`）。
NixOS の既定の `suspend` は、VM のメモリを `/var/lib/libvirt/qemu/save/`（`/` の中）に書き出し、次の起動で復元する。この VM では使えない。
2026-10-25 に試すと、書き出しでホストの再起動に約 5 分かかり、次の起動での復元は virtiofs の状態を読み込めずに失敗した（`Failed to load element of type virtio-fs back-end state for back-end`）。保存ファイルは `/` を埋めたまま残った。
ホストの起動時には、停止前に動いていた VM も起動しない（`onBoot = "ignore"`）。既定の `start` では、その VM を通常起動するので、使うときだけ起動する方針と合わない。
代償として、ホストを止めると Windows で開いていたアプリの状態は失われ、Windows の終了が遅いとホストの停止も最大 300 秒待つ。

退けた案は次の二つ。

- FreeRDP を閉じたら自動で VM をシャットダウンする: 止め忘れはなくなるが、ウィンドウを閉じただけで保存していない作業ごと Windows が終了し、再接続もできなくなる。
- 閉じたら libvirt の managed save で状態を保存し、次回すぐに再開する: 起動待ちはなくなるが、保存先の `/` は空きが 13 GB（使用率 97%）しかなく、最大 12 GiB のメモリの内容を書き込むと埋まりかねない。再開後は VPN の接続も切れているので、再接続の手間は残る。virtiofs の共有を持つままでは、保存した状態から復元できない（上の段落）。

VM の IP は libvirt の DHCP で割り当てられ、変わりうるので、ランチャーは問い合わせのたびに引き直す。
libvirt の NSS モジュールで VM の名前を引けるようにする案は、一つのスクリプトのためにシステムの名前解決を変えることになるので採らない。

## CPU のピン留めをしない

[win11.xml](../../hosts/nixos-desktop/win11.xml) では `<cputune>`（`vcpupin`、`emulatorpin`、`iothreadpin`）を指定せず、vCPU・エミュレータ・IOThread の割り当てをすべてホストのスケジューラに任せる。

ホスト側で VM 専用のコアを分離しておらず、ブラウザ、ビルド、GameMode（[hosts/nixos-desktop/default.nix](../../hosts/nixos-desktop/default.nix) の `pin_cores`）が同じ CPU を使うため、vCPU を特定コアに固定するとホスト側の負荷と重なったときに空きコアへ逃がせない。

また、libvirt 12.8.0（QEMU ドライバ、Linux 6.18.66 cgroup v2）では、`<vcpupin>` と `<vcpu cpuset>` を省略して `<emulatorpin>` だけを書くと、文書（`formatdomain.html` の `vcpupin` 節）の「vCPU は既定で全物理 CPU にピン留めされる」という記述に反して、全 vCPU スレッドが `<emulatorpin>` のコアだけに閉じ込められる。
libvirt は `libvirt/vcpu*/cpuset.cpus` には全 CPU を設定するが、QEMU 起動時に設定した `<emulatorpin>` の `sched_setaffinity` マスクを vCPU スレッドが引き継ぎ、`<vcpupin>` がないとそのマスクを上書きしないためである。
16 vCPU が少数のコアに押し込められるとスピンロック保持者のプリエンプションが連鎖して極端に遅くなるので、`emulatorpin` だけを書く形も取らない。

## 止め忘れの通知と二重起動

FreeRDP のウィンドウだけを閉じると VM は動いたまま残るので、ランチャーは通知で知らせ、ボタンから止められるようにする。
スタートメニューからシャットダウンしたときも FreeRDP が先に終わり、VM が止まるのはその数十秒後になる。そのまま状態を調べると止め忘れと区別できないので、ランチャーは FreeRDP が終わってから VM が止まるのを最大 60 秒（2 秒おきに 30 回）待ち、それでも動いているときだけ通知する。
通知を後から操作できる場合、古い通知のボタンを後から押すと、そのとき使っている別のセッションの Windows まで止めてしまう。
これを防ぐため、ランチャーは起動を待つ間から FreeRDP が終わるまで `$XDG_RUNTIME_DIR/windows-vm.lock` を `flock` で握り、ボタンの処理はロックを握れたときだけ VM を止める。
同じロックで二重起動も止める。同じ VM に二つ目の RDP 接続を張ると、一つ目が切れるからである。

起動を待つ間も毎回 VM の状態を調べ、`running` でなくなったら時間切れを待たずに知らせて終わる。待ち続けるとロックを握ったままになり、もう一度開いても二重起動として断られる（2026-10-15 に、待機中に VM の電源が切れてこの状態になった）。
1 分ほど（30 回の問い合わせ）待っても接続できないときは、更新の適用中かもしれないことと、SPICE で画面を見られることを一度だけ通知する。

アプリ一覧から起動すると端末がなく、エラーの出力が見えない。
想定した失敗（VM の状態、起動待ちの間の停止とタイムアウト、二重起動）は内容を通知し、それ以外の失敗も終了時に通知する。

## Windows 側から切断されたら FreeRDP を終わらせる

FreeRDP 3.33.0 の SDL のクライアントは、切断理由を終了コードに変換する表（`client/SDL/SDL3/sdl_utils.cpp` の `sdl_exitCode_map`）が誤っている。
Windows をシャットダウンしたときに届く `ERRINFO_RPC_INITIATED_DISCONNECT` が正常な切断に対応せず、接続失敗として扱われる。
接続失敗のとき、クライアントはエラーのダイアログ（「Terminate with (null) due to ERROR_INFO ERRINFO_RPC_INITIATED_DISCONNECT」）を出し、それが閉じられるまで終わらない（`sdl_context.cpp` の `sdl_client_cleanup` と `shallAbort`）。
そのためウィンドウが残り、ランチャーも FreeRDP の終了を待ったまま進まなかった（2026-12-02）。

上流の修正（FreeRDP PR #14168、commit 8e2a9000。3.34.0 で取り込み済み）を [props/windows/freerdp-grab-once](../../props/windows/freerdp-grab-once/default.nix) に `disconnect-exit-code.patch` として当てる。
修正後は、Windows 側からの切断・ログオフで、xfreerdp と同じくダイアログを出さずに終わる。
nixpkgs の `freerdp` が 3.34.0 以上になったら、このパッチを外す。

## キーボードを掴むのは右 Alt の直後だけにする

FreeRDP がキーボードを掴んでいる間は、Wayland の keyboard-shortcuts-inhibit でホストのショートカットを Windows に渡すよう求める。普段はホストで Niri の操作を使い、右 Alt を押した直後のショートカット一回だけを Windows に渡す方針にする。キー入力を渡すパッチと AltGr の配列は維持するが、Niri 上での抑止と解除は実機未確認。

FreeRDP 3.31.1 の SDL のクライアントは、マウスがウィンドウに入るとキーボードを掴み、出ると放す（`client/SDL/SDL3/sdl_disp.cpp`。2026-10-16 の master でも同じ）。ホットキーは、その状態を反転させるだけである。
普段を掴まない状態にする設定はない。`-grab-keyboard` にすると、ホットキーでも掴めなくなる（`sdl_input.cpp` の `keyboard_grab` が、ホットキーの指示と `FreeRDP_GrabKeyboard` の論理積をとる）。
そこで、FreeRDP にパッチを当てる（[props/windows/freerdp-grab-once](../../props/windows/freerdp-grab-once/default.nix)）。

- マウスがウィンドウに入っても掴まない。
- ホットキーを押すと掴み、そのあとに押したキーがすべて離されたところで放す。Alt を押したまま Tab を何回か押す操作は、Alt を離すまでで一回になる。
- ほかのキーを押す前にもう一度ホットキーを押すと、掴むのをやめる。マウスがウィンドウから出たときも放す。
- ホットキーを押し続けたときのキーリピートでは切り替えない。

パッチはランチャーが使う FreeRDP にだけ当て、nixpkgs の `freerdp` は差し替えない。差し替えると、ほかの FreeRDP 利用パッケージまで作り直しになる。
代償として、FreeRDP を手元でビルドする。nixpkgs の FreeRDP が更新されてパッチが当たらなくなると、ビルドが失敗するので、差分を当て直す。
FreeRDP に、マウスが入っても掴まない設定か、一回だけ掴むホットキーが入ったら、パッチを外して設定に移す。

キーボードを掴む要求は非同期なので、右 Alt の直後のキーがホストへ届く可能性がある。適用後に Super と Alt+Tab、全画面からの復帰を確かめる。Niri の `Mod+Escape` は `allow-inhibiting=false` で `toggle-keyboard-shortcuts-inhibit` に割り当て、アプリに抑止されていてもホスト側で解除できるようにする（[Niri](../howtouse/niri.md)）。

FreeRDP 3.31.1 の SDL のクライアント（`client/SDL/SDL3/sdl_input.cpp`）では、キーが押されたときに、その時点の修飾キーの状態が `SDL_KeyModMask` を含み、押されたキーが `SDL_Grab` と一致すると、掴みを切り替える。一致したキーは Windows に送らない。
修飾キー自身を `SDL_Grab` に指定してもこの条件は満たせるので、`SDL_Grab` を `SDL_SCANCODE_RALT` にして、右 Alt の単独押しで掴む。
設定は `~/.config/freerdp/sdl-freerdp.json` から読まれる。FreeRDP はこのファイルに書き込まないので、Home Manager から置く。

`SDL_KeyModMask` は `KMOD_MODE` にする。
Niri に生成するキー配列は `us+altgr-intl`（[hosts/nixos-desktop/default.nix](../../hosts/nixos-desktop/default.nix)）で、右 Alt は AltGr（`ISO_Level3_Shift`）になる。
SDL 3.4.10 は `ISO_Level3_Shift` をキーコード `SDLK_MODE` に変換し（`src/events/SDL_keysym_to_keycode.c`）、`SDLK_MODE` が押されている間は `KMOD_RALT` ではなく `KMOD_MODE` を立てる（`src/events/SDL_keyboard.c`）。
`KMOD_RALT` では、右 Alt が AltGr の配列（`us` に `lv3:ralt_switch` を足したもの）で押しても切り替わらなかった（2026-10-15）。
右 Alt を AltGr のままにするのは、アクセント付きの文字とデッドキーを AltGr で打つためである。`lv3:ralt_switch` を外して `KMOD_RALT` に合わせる案は、AltGr がなくなるので退けた。
配列を変えて右 Alt が AltGr でなくなると、切り替えは発動しない。契約（[tests/default.nix](../../tests/default.nix)）で、デスクトップの配列が `us+altgr-intl` であることを確かめている。

右 Ctrl と Fn も候補にしたが、使わない。HHKB には右 Ctrl がない。Fn は、つないでいるキーボード（HHKB-BT Keyboard と SEM USB Keyboard）がどちらもキーボードの中で処理し、OS に送らない（カーネルが示す各デバイスのキーの一覧に `KEY_FN` がない）。
右 Alt を使えるように、keyd の右クリックの連打は、◇ + 右 Alt で入り切りするレイヤー（`toggle(turbo)`）に置く（[mouse_turbo.nixos.nix](../../props/hardware/mouse_turbo.nixos.nix)）。普段のモードでは右 Alt がそのままアプリに届く。

連打の間隔はホストの `turbo_interval_ms` で指定する。40ms にするのは、Minecraft の tick（50ms）ごとに少なくとも1回のクリックを届けるため。押しっぱなしの経路には rightClickDelay があるが、クリックを消費する経路にはない。50ms ちょうどでは keyd の周期が伸びたときにクリックのない tick が生じる。押下状態を保持する待ちは keyd のイベントループも止めるため入れない。食事・弓・盾のような継続使用は毎 tick キャンセルされるので、ターボには使えない。
起動時と keyd の再起動後は普段のモードになる。いまどちらのモードかは画面に出ない。

keyd に右 ◇ の「叩いたら右 Ctrl」（`overload`）を作らせる案は退けた。keyd は叩いた動作を、押す信号と離す信号を間を置かずに続けて送る。FreeRDP は押した信号を処理する時点で修飾キーの状態を読むので、その時点ではもう離されていて、切り替えが発動しないおそれが高い（ソースからの推論で、試してはいない）。

代償は次のとおり。

- 右 Alt が Windows に届かなくなるので、Windows では AltGr の文字を打てない。左 Alt は使える。
- FreeRDP のほかのホットキーも右 Alt との組み合わせになり（全画面は右 Alt + Enter）、押すと掴みも一緒に始まる。次に押したキーを離すまで掴んだままになる。
- ターボのモードの間は、右 Alt が連打に使われるので切り替えられない。ホストでも AltGr の文字を打てない。
- ◇ + 右 Alt は keyd が消費するので、◇ + Alt + キーのショートカットは左 Alt で押す。Niri の個人設定や Windows（◇ + Alt + K のマイクのミュート、Xbox Game Bar の ◇ + Alt + R など）で使う場合も同じ。◇ + Alt だけで動くものはない。
- `sdl-freerdp.json` は、このユーザーが起動するすべての `sdl-freerdp` に適用される。パッチのない `sdl-freerdp` を直接起動すると、右 Alt は掴むか放すかの切り替えになる。virt-manager など、ほかのツールでは別のキーを使う。

修飾キーの状態は、イベントを処理する時点で `SDL_GetModState()` から読まれる。そのため、ごく短く叩くと、処理の前に離したとみなされて取りこぼす可能性がある。
右 Alt で掴むことは別のコンポジタではパッチの前後に確認したが、Niri では未確認。取りこぼしが目立つなら、修飾キーと別のキーの組み合わせ（右 Alt + G など）に戻す。

## 会社 PC との接続で分かったこと

VM の中の mstsc は手元の MotionPro（`127.0.0.1`）に接続し、MotionPro がその通信をトンネルで会社へ送る。
YouTube などの通信はこのトンネルを通らないので、家の回線が速くても、トンネルの速さについては何も分からない。

MotionPro のトンネルのプロトコルを TCP から UDP に変えると、mstsc の接続情報が示す帯域は 460 Kbps から 1.14 Mbps に、RTT は 53 ms から 45 ms になった（それぞれ一回ずつの測定）。
mstsc は手元の MotionPro に TCP で接続するので、接続情報のトランスポートは UDP にしても TCP のまま表示される。
UDP でトンネルを張れたことは、MotionPro のプロセスが外向きの UDP ポートを開いていることで確かめた。
Array Networks の SSL VPN が DTLS（UDP）のトンネルを持つことは、[OpenConnect の資料](https://www.infradead.org/openconnect/array.html) にも書かれている。

会社 PC の RemoteFX のパフォーマンスカウンタの RTT は当てにしない。
従来の mstsc では UDP の RTT が常に 0 になり、TCP の RTT も動かなくなるという報告があり（[Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/109572/remotefx-rtt-performance-counters)）、今回も 3 回とも同じ値だった。
mstsc の接続バーから開く接続情報のほうを使う。

会社 PC とのクリップボードは連携しない。
会社 PC では `fDisableClip` がポリシーに設定されておらず、`WinStations\RDP-Tcp` の値も `0` で、`rdpclip` も動いていた。
止めているのは MotionPro が mstsc に渡す接続設定かゲートウェイで、会社の管理によるものなので回避しない。

## 会社 VPN の通信だけをテザリングへ流す

[connect_to_ss.nixos.nix](../../props/windows/connect_to_ss.nixos.nix) は `networking.networkmanager.dispatcherScripts` に [work-vpn-tethering-route.sh](../../props/windows/work-vpn-tethering-route.sh) を置き、接続名が `tethering-*` のプロファイルが `up` または `dhcp4-change` になったときに、`/etc/work-vpn-hosts` の各エントリを `getent ahostsv4` で引いて `/32` ルートをそのインターフェースへ向ける。

`win11` 全体（`virbr0` の通信全体）をテザリングへ向ける案は採らない。VM 全体を流すと、起動後に走る Windows Update や Defender 更新の大量通信までモバイル回線に載ってしまう。MotionPro の接続先 IP だけに向ければ、ホストの通信も VM 内の更新も有線（`enp5s0`）に残る。

テザリングのプロファイルには `ipv4.never-default yes` と `ipv6.method disabled` の両方を付ける。有線回線にグローバル IPv6 がなく `virbr0` も IPv4 専用のため、テザリングの IPv6 を有効のままにするとホスト側のブラウザ通信が IPv6 優先でモバイル回線へ流れる。

NetworkManager 1.58.1 では `ipv4.never-default yes` のプロファイルで `IP4_GATEWAY` が空になるため、dispatcher は `DHCP4_ROUTERS` を優先してゲートウェイを読む。また、Android のテザリングは接続のたびにゲートウェイ IP を変えうるため、プロファイルの静的ルートではなく接続時の `DHCP4_ROUTERS` を使って動的に張る。

Wi-Fi プロファイル自体は `networking.networkmanager.ensureProfiles` で宣言せず、ローカルの NetworkManager 状態に任せる。`flake_public` の秘密復号（[secrets.home.nix](../../props/personal/secrets.home.nix)）は Home Manager 側でユーザーホーム配下に置く設計で、システム（root）用の復号基盤がないためである。同じ理由で、会社の接続先ホスト名もリポジトリに書かず `/etc/work-vpn-hosts` から読み、ファイルが無いホストでは何もしない。
