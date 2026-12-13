# Niri のセッション

使い方: [Niri](../howtouse/niri.md) / [キーの変換](../howtouse/keyboard-layers.md)
実装: [desktop.star](../../config/elements/desktop.star) / [niri_config.star](../../config/elements/niri_config.star) / [display_layout.star](../../config/elements/display_layout.star) / [niri_overlay.star](../../config/elements/niri_overlay.star) / [quickshell_hub_base.star](../../config/elements/quickshell_hub_base.star) / [niri.star](../../config/elements/niri.star)

## ログイン画面と共通サービスを GNOME から外す

ログイン画面は greetd の上の tuigreet（文字だけの画面）にし、ログインすると `niri-session` を起動する（[greetd.star](../../config/elements/greetd.star)）。セッションは Niri だけなので、tuigreet にセッションを選ばせない。仮想コンソールのキー配列は `console.useXkbConfig` で Niri と同じ XKB の配列にする。GDM は GNOME Shell と gnome-settings-daemon を連れてくるので使わない。

Niri の外側で要る共通サービスは、GNOME セッションを前提にしない部品で揃える（[niri.star](../../config/elements/niri.star)、[niri-portals.nix](../../modules/nixos/niri-portals.nix)）。

| 役割 | 部品 | 理由 |
|---|---|---|
| Secret Service | oo7（`services.oo7`） | `login` の PAM に入る `pam_oo7.so` が、認証時にパスワードを預かり、セッション開始時にユーザーの oo7-daemon のソケット（`$XDG_RUNTIME_DIR/oo7/pam.sock`）へ渡して解錠する。greetd の PAM は `login` を substack するので、tuigreet のログインでも解錠される。linger で daemon がログイン前から動いていても、同じソケットで解錠する。gnome-keyring の `~/.local/share/keyrings` の鍵束は、初めて解錠したときに oo7 の形式へ移し、元のファイルは消さずに `.migrated` の印を付ける（oo7 0.7.1 の `server/src/migration.rs`） |
| SSH エージェント | OpenSSH の ssh-agent（`programs.ssh.startAgent`） | gnome-keyring を切ると、それに連動する gcr-ssh-agent も既定で無効になる。`AddKeysToAgent yes`（`Host *`）で、ssh が鍵を初めて使ったときにエージェントへ入る |
| polkit エージェント | soteria（`security.soteria`） | どのデスクトップでも動き、nixpkgs にユーザーユニットがある |
| ファイル選択、画面共有、スクリーンショット | xdg-desktop-portal-cosmic | 固定した Niri が実装する `ext-image-copy-capture` で画面を取り込むので、Mutter 互換の D-Bus を使う GNOME の portal が要らない |
| その他の portal | GTK の portal（既定）、Secret は oo7-portal | Settings（色の設定）、Access、Notification を GTK が受け持つ |
| ファイラー | COSMIC Files（[cosmic_files.star](../../config/elements/cosmic_files.star)） | `inode/directory` の既定にし、`xdg-open` とハブの Files はこれで開く。`org.freedesktop.FileManager1` は登録しない。それを持つ cosmic-files-applet はデスクトップアイコンも描くからである。ブラウザの「フォルダーを開く」は親フォルダーを COSMIC Files で開き、ファイルは選択されない |

nixpkgs 26.11 の `programs.niri` は `gnome-keyring` を `mkDefault` で有効にし、portal の組（`xdg-desktop-portal-gnome` と `Secret = gnome-keyring`）を `mkDefault` なしで書く（[nixpkgs ddb397f の niri.nix](https://github.com/NixOS/nixpkgs/blob/ddb397fda8b255035d717e1d2b9170f57a8edfc7/nixos/modules/programs/wayland/niri.nix)）。そのため gnome-keyring は明示して切り、portal の組は `mkForce` で置き換える。`useNautilus = false` で、GNOME の portal のファイル選択用に D-Bus へ登録される Nautilus も外す。

COSMIC の portal で画面共有の映像が流れなかったときは、`xdg-desktop-portal-gnome` を `extraPortals` に戻し、`ScreenCast` だけを `gnome` にする（GNOME の portal は Niri の `org.gnome.Mutter.ScreenCast` を使う）。

## 常駐サービスとホーム設定の境界

オーバーレイのハブと通知（`quickshell-overlay-hub`）、`cliphist-watch`、`swayidle`、`kanshi` などの常駐サービスはシステムが提供するユーザーユニットで起動し、Home Manager に同名のデーモンを作らない。`swaylock` には設定ファイルを明示して、パッケージの既定の探索先に依存させない。単機能 UI（`waybar` / `swaync` / `vicinae`）と簡易スクラッチパッド（`niri_ng_draft` / `niri_floating_toggle`）の定義は比較・ロールバック用に `config/elements/` へ残し、[単体検証用のホスト](../../tests/hosts/test-niri-modular.toml)でのみ選ぶ。

一方、Niri の設定ファイルは Home Manager 側（`~/.config/niri/config.kdl` と `~/.config/niri/generated.kdl`）へ一本化し、`/etc/niri/` のシステム既定は置かない。Niri を使う別ユーザー（`mase` 等）も各ユーザーの Home Manager で環境を管理する方針とし、基本操作のキー割り当てや見た目までシステムとホームで二重管理しない。個人の Niri、Quickshell ハブ、kanshi の設定は [Dev モード](../howtouse/dotfiles-mode.md) 経由の symlink とし、既定は Nix store、ライブ編集・GUI 保存時のみ各ユーザーの checkout へ切り替える（`switch` 時に自動で Nix store へ戻る）。

## ディスプレイ配置を GUI 編集と宣言的管理で両立する

ディスプレイ配置の GUI には nixpkgs 標準の `wdisplays` を使う（固定済み nixpkgs 26.11 の `wdisplays 1.3.0`、`artizirk/wdisplays` タグ `1.3.0`）。外部の独自 GUI（`kanshi-gtk4`・`kanshi_gui`・`monitoradlo`）を独自パッケージとして保守するより負担が小さく、`wdisplays 1.3.0` の `src/store.c` が `kanshi` 設定の読み書きと `kanshictl reload` による再読み込みを標準で備えるため。

- **ディレクトリ単位の symlink と Git 管理**: Home Manager ユーザーは `~/.config/kanshi` ディレクトリを `dotfiles-mode` 経由で結び（既定は Nix store、[Dev モード](../howtouse/dotfiles-mode.md) で `kanshi` を ON にしたときだけ checkout の [modules/home-manager/gui/kanshi/](../../modules/home-manager/gui/kanshi/config) を指す）、`dconf`（`network/cycles/wdisplays/save-kanshi-config`、`resources/wdisplays.gschema.xml`）で「Save to kanshi Config」を既定で有効にする。`wdisplays 1.3.0` は `g_file_set_contents`（一時ファイル作成後に `rename`）で書き戻すため、ファイル単位ではなくディレクトリ単位の symlink にしてリンク切れを防ぐ。GUI 保存後は `git diff` とコミットで宣言的に履歴を残し、他ホストへ共有する。
- **非 Home Manager ユーザーへのフォールバック**: `kanshi 1.9.0`（`emersion/kanshi` タグ `v1.9.0`、`main.c` の `read_config`）は既定で `$XDG_CONFIG_HOME/kanshi/config` のみを探し、無ければ終了する。`kanshi.service` はラッパ（`kanshi-session`）経由で起動し、ユーザーの `kanshi/config` が読めるならそれを、読めない場合（`mase` や checkout 未配置時）はリポジトリの同じ内容から生成した `/etc/kanshi/config` を正本とする。
- **セッション中の選択を実効設定へ投影する**: `kanshi 1.9.0`（`main.c` の `match_and_apply`）は一致するプロファイルが無くなった時点で現在のプロファイルを忘れ、再接続後は設定ファイル順で最初に一致したプロファイルを適用する。`kanshictl switch` の選択はこの状態にしか残らないため、液タブの電源投入や省電力からの復帰で起きる HPD の瞬断で、起動時の既定へ戻ってしまう。正本は既定で Nix store にあり書き換えられないので、`kanshi-switch` は選択したプロファイル名を `$XDG_RUNTIME_DIR/kanshi/selected` に記録し、正本のそのプロファイルを先頭へ移した写しを `$XDG_RUNTIME_DIR/kanshi/config` に書き出す。`kanshi-session` と `ExecReload` はこの写しを作り直してから `kanshi` に読ませる。`kanshi_reload_config` は現在のプロファイルを捨てて先頭から一致を探すので、切替時は写しを `reload` してから `switch` する。瞬断中で `switch` が失敗しても、再接続時に選択したプロファイルが適用される。`$XDG_RUNTIME_DIR` はログアウトで消えるため、次のログインでは正本の先頭（起動時の既定）に戻る。
- **`output *` の汎用プロファイルを置かない**: `wdisplays 1.3.0`（`src/store.c` の `match_profile`）は接続出力数とプロファイル内の `output` 数が一致するとき `output *` に一致し、そのプロファイルを上書きする。1 画面構成を保存した際に `output *` が特定ディスプレイの解像度・倍率へ書き換わるのを防ぐため、既定ファイルには `output *` を置かない。`kanshi 1.9.0`（`config.c`・`main.c`）はプロファイル 0 件の設定を受け入れ、一致しない構成では出力を変更しないため、未知の単体接続にも干渉しない。
- **ホスト分岐を避ける**: `wdisplays 1.3.0`（`src/store.c` の `append_criteria`）は新規プロファイルの識別子に `Make Model Serial` を使うため、1 つの `kanshi/config` を `nixos-desktop` と `nixos-spin713` でそのまま共有できる（[構成の境界](configuration.md#ホストによる違いを受け持つ場所)）。
- **名前付きプロファイル切替・管理（`kanshi-switch`＋Quickshell ハブ連携）**: `wdisplays 1.3.0` には名前付きプロファイルの切替・起動時既定の変更・2 つ目以降の個別編集・削除の UI が無いため、[kanshi-switch.py](../../modules/home-manager/gui/kanshi-switch.py) が `fuzzel 1.14.1` と一時ファイル経由の `wdisplays --kanshi` 呼び出しを組み合わせてこれらを完結させる。起動時の既定は別状態ファイルを持たず `kanshi/config` 先頭へのブロック移動で宣言的に表す。編集中に `wdisplays 1.3.0`（`src/store.c`）が `kanshictl reload` を呼んで既存の先頭プロファイルへ巻き戻すのを防ぐため、`wdisplays` 実行中だけ `PATH` 先頭に no-op の `kanshictl` を置く。これだけでは HPD の瞬断が続く間に `kanshi` 本体が出力を書き換えて `wdisplays` の表示と競合するため、`kanshi.service` が動いていれば `wdisplays` の実行中は止める。ウィンドウ終了後に正本を原子的に差し替え、作成・編集したプロファイルを先頭にした実効設定を書き出してから `kanshi.service` を再開するので、再開した `kanshi` は古いプロファイルを経由せずに新しい配置を適用する。キャンセルや例外のときも再開する。日々の切替は [RightColumn.qml](../../modules/home-manager/gui/quickshell/hub/RightColumn.qml) が `kanshi-switch --status-json` を読んでピルボタン（既定に `★` 付き）として表示し、`quickshell_hub_base` の `requires` に `display_layout` を明示する。

## KDL の寄与と手編集を分ける

ホストや有効コンポーネントと連動する設定（XKB、環境変数、Quickshell ハブ・ロック・音量・画面回転などの寄与）だけを [niri_config.star](../../config/elements/niri_config.star) が `~/.config/niri/generated.kdl` に生成し、基本の操作キー・見た目・個人設定をまとめたホームの [config.kdl](../../modules/home-manager/gui/niri/config.kdl) から `include "generated.kdl"` で読み込む。同じファイル内で `input` や `binds` を重複させるとエラーになるが、別ファイルの節は合成される。include の後のキー割り当ては、同じキーの生成設定より優先される。[Niri 26.04 の ConfigPart](https://github.com/niri-wm/niri/blob/8ed0da44d974c32c6877d2f4630c314da0717ecb/niri-config/src/lib.rs) がこの区別を実装する。

寄与同士の同一キーや、値が異なる環境変数は confgen で拒否する。生成成功だけでは KDL の正しさを保証できないため、[構文の check](../../tests/elements/niri.nix) は、寄与なし・デスクトップ一式・センサー付きの設定を Niri 自身で読む。

XDG Autostart は `xdg-desktop-autostart.target` に統一する。`niri.service` がこれを要求する。dex を追加すると二重起動になる。アプリを直接 systemd サービスにしない理由と背景ワークスペースは [既定アプリ](default-apps.md) を参照。

## Niri は khimoo/niri の overlay ブランチを使う

[niri.star](../../config/elements/niri.star) は flake の入力 `niri`（`github:khimoo/niri/overlay`、`flake.lock` で `84e17c94` に固定）のパッケージを使い、`nixpkgs` を追従させる。このブランチは `niri-wm/niri@0e0d706c3bb7efec978ae4d16190a1c85755dbea`（2026-11-28 の main）を含み、その上にオーバーレイ（`overlay` の節、`open-in-overlay` のウィンドウルール、`toggle-overlay` などのアクションと IPC、`recent-windows` の `scope="overlay"`）を足している。

`335b91aa` は IPC のウィンドウ情報に2つのフィールドを足している（`niri-ipc/src/lib.rs`）。`Window.overlay_output` は、`is_in_overlay` が `true` のときにそのウィンドウを持つオーバーレイのモニターのコネクタ名（`DP-1` など）で、それ以外は `null` である。オーバーレイのウィンドウには `workspace_id` が無いので、これが無いとどのモニターにあるかが分からない。`WindowLayout.column_display` は、タイルのウィンドウが入っている列の表示（`"Normal"` か `"Tabbed"`）で、フローティングのウィンドウでは `null` である。

ハブを Super 単押しで開くのに、修飾キー単独のバインドとリリース時のバインド（[PR #3621](https://github.com/niri-wm/niri/pull/3621)、`75db0a3c` で 2026-10-25 にマージ）が要る。26.04 にはどちらもない。オーバーレイは niri-wm/niri のどのリリースにもない。

nixpkgs の `pkgs.niri` には、オーバーレイが niri-wm/niri に取り込まれ、それを含むリリースが `flake.lock` で固定した nixpkgs に入るまで戻せない。オーバーレイをやめて戻すときは、`desktop` を `quickshell_hub` に替えてから、[niri.star](../../config/elements/niri.star) の参照を `pkg("niri")` に変え、`niri-config-syntax` で生成 KDL を読めることを確かめる。

## Super 単押しは Niri のリリースバインドで受ける

オーバーレイは `Mod pass-through=false { release { toggle-overlay; }; }` で開閉する。リリースだけのバインドは、Mod を押している間にほかのキーかマウスボタンを押すと実行されないので、`Mod+H` などと共存できる。リリースだけのバインドは既定でアプリにも Mod のキーイベントを渡す。`pass-through=false` で止め、ハブを開く操作をフォーカス中のアプリに渡さない（固定した commit の [Key Bindings](https://github.com/niri-wm/niri/blob/0e0d706c3bb7efec978ae4d16190a1c85755dbea/docs/wiki/Configuration:-Key-Bindings.md)）。

keyd の `overload(meta, f24)` で Super 単押しを F24 に変える案は退けた。keyd が Super の押下・解放の間に Ctrl（修飾キーのガード）と F24 を挟むので、Windows VM（`sdl-freerdp`）で右 Alt の直後に Super を単押ししても、Windows には Super の単押しとして伝わらない。

アプリがショートカットを抑止している間は、Niri はこのバインドを実行せず、Mod をアプリへ渡す（同じ commit の [`should_intercept_key`](https://github.com/niri-wm/niri/blob/0e0d706c3bb7efec978ae4d16190a1c85755dbea/src/input/mod.rs)）。FreeRDP は右 Alt の直後だけ抑止を求めるため、Niri 上で `sdl-freerdp` が XWayland（`xwayland-satellite`）へ落ちて `keyboard-shortcuts-inhibit` が届かなくなるのを防ぐ目的で [windows_vm_gui.star](../../config/elements/windows_vm_gui.star) に `SDL_VIDEO_DRIVER=wayland,x11` を設定している。2026-12-03 に Niri（`0e0d706`）と Windows VM（`SDL_VIDEO_DRIVER=wayland`）で右 Alt → Super の動作を実機で確認した。

keyd 2.6.0 では、`layer(meta)` の単押しにガードの Ctrl は付かない。デスクトップの ◇ + 右 Alt（ターボの切り替え）では、Super を離すときに Ctrl が挟まる。この Ctrl で Niri のリリースバインドが取り消され、ハブは開かない（[keyboard.c](https://github.com/rvaiya/keyd/blob/v2.6.0/src/keyboard.c) の `OP_LAYER` と `update_mods`、`keyd` の `test-io` で確認）。

## オーバーレイにハブとアプリを置く

[niri_overlay.star](../../config/elements/niri_overlay.star) は、Niri のオーバーレイ（モニターごとに通常のワークスペースとは別に持つ、横スクロールの列）に、ハブと常駐アプリのウィンドウを置く。アプリは `spawn-at-startup` で起動し、`open-in-overlay` のウィンドウルールでオーバーレイに置く。`overlay` の節の `default-focus-app-id "org.quickshell"` で、開いたときにハブへフォーカスを移す。

オーバーレイのウィンドウは Niri が管理する普通のウィンドウなので、ハブから開くアプリ、ダイアログ、通知のポップアップは、どれも同じ `WAYLAND_DISPLAY` の上に出る。通常のワークスペースに新しいウィンドウが開くか、そこのウィンドウにフォーカスが移ると、Niri がオーバーレイを閉じる（`7027a805` の `src/layout/mod.rs` の `add_window` と `activate_window`）。そのため Media Pinboard の付箋の編集画面（`ng-pin-edit`）にも `open-in-overlay` を付け、開いてもオーバーレイが閉じないようにしている。

Quickshell ハブは作り直さず、中身を [HubContent.qml](../../modules/home-manager/gui/quickshell/hub/HubContent.qml) に移し、外枠だけを2つ持つ。全画面の layer-shell の [HubWindow.qml](../../modules/home-manager/gui/quickshell/hub/HubWindow.qml) は `quickshell_hub` が、通常のウィンドウの [HubFloatingWindow.qml](../../modules/home-manager/gui/quickshell/hub/HubFloatingWindow.qml) はオーバーレイが使う。ハブの QML と補助スクリプトは両者が共有する [quickshell_hub_base.star](../../config/elements/quickshell_hub_base.star) に置き、`desktop` の `requires` の1語で切り替えられるようにした。オーバーレイのハブ、通知サーバー、ポップアップは1つの Quickshell（[overlay.qml](../../modules/home-manager/gui/quickshell/hub/overlay.qml)）で動く。

ハブのウィンドウには、オーバーレイの開閉が `configure` でもキーボードのフォーカスでも伝わらない。ハブは `niri msg --json event-stream` の `OverlayOpenedOrClosed` で開閉を追い、閉じている間は右カラムの明るさなどの読み取りを止める。開いたときにはウィンドウ一覧を読み直す。ハブの `Notify` タブから通知を開くとき、送り主のアプリのウィンドウがオーバーレイにあれば、そのアプリが xdg-activation で自分のウィンドウを前に出すので、ハブはオーバーレイを閉じない。閉じると、そのアクティベーションと競合する。

TwinDesk、付箋、Thunderbird、Discord は単一インスタンスのアプリで、先に起動したプロセスがあると、後からの起動はそのプロセスに処理を渡して終わる。そのため `niri_overlay` は `gui_apps` に `launched_elsewhere` を寄与し、これらの autostart を止める。`niri-session-restore` も、これらのアプリとハブを通常のワークスペースでは起動し直さない。`quickshell_hub` に戻すと autostart が戻り、TwinDesk は従来どおりトレイで起動する。Slack は `gui_apps` に起動設定を登録しない。

flake の入力 `qml-media-pinboard` は `nixpkgs` を追従させ、ハブの Quickshell と同じ Qt を使う。

## ウィンドウの配置を保存して戻す

[restore_desktop_session.star](../../config/elements/restore_desktop_session.star) が入れる `niri-session-restore`（[session-restore.py](../../modules/home-manager/gui/niri/session-restore.py)）は、通常のワークスペースとオーバーレイの両方のウィンドウの並びを `${XDG_STATE_HOME:-$HOME/.local/state}/niri-session/session.json` に保存し、次のログインで戻す。Niri とは `$NIRI_SOCKET` の Unix ソケットで、1行1つの JSON の要求と応答をやり取りする（`335b91aa` の `niri-ipc/src/socket.rs` と同じ形式）。

- **保存する内容**: モニターごとに、通常のワークスペース（`idx` と名前）とオーバーレイのそれぞれで、列を左から、列の中のウィンドウを上から記録する。列ごとに表示（`normal` か `tabbed`）と幅、縦に並べた `normal` の列ではウィンドウごとの高さ、フローティングのウィンドウは幅と高さを持つ。ウィンドウは `app_id` で見分け、ハブ（`org.quickshell`）だけはタイトルも記録する。起動中だけ出て本体のウィンドウが開くと閉じるスプラッシュ（いまは Discord の `Discord Updater`）は、保存せず、記録の位置も渡さない。スプラッシュが本体と同じ `app_id` で先に開き、記録の位置を取ったまま閉じると、本体が既定の位置に開くため。Wayland にはスプラッシュかどうかを伝える仕組みが無い（X11 の `_NET_WM_WINDOW_TYPE_SPLASH` に当たるものが `xdg-shell` に無く、Niri の IPC も伝えない）ので、`session-restore.py` の `TRANSIENT_WINDOWS` に `app_id` と題名の組で書く。幅と高さは `window_size`（枠線を含まない大きさ）を使う。`SetColumnWidth` と `SetWindowHeight` の `SetFixed` が枠線を含まない大きさを受け取るので（`335b91aa` の `src/layout/scrolling.rs`）、`tile_size` を保存すると、保存と復元を繰り返すたびに枠線の分だけ広がる。
- **起動コマンド**: 通常のワークスペースのウィンドウには、`$XDG_DATA_HOME` と `$XDG_DATA_DIRS` の `applications` から探した `.desktop` の `Exec=` を `launch_command` として残す。ファイル名、大文字小文字を無視したファイル名、`StartupWMClass` の順に探し、`NoDisplay=true` の項目はほかに候補が無いときだけ使う。`Terminal=true` なら `xdg-terminal-exec` を前に付ける。オーバーレイのウィンドウは `niri_overlay` の `spawn-at-startup` が起動するので、起動コマンドを持たない。
- **起動しないアプリ**: `restore_desktop_session.star` の `skip_spawn_apps` に挙げたアプリ（オーバーレイか XDG Autostart がログイン時に起動するものと、二重に起動すると困る常駐アプリ）は、保存した数に足りなくても起動しない。開いていれば並べ直す。
- **ホストで分岐しない**: モニターを `make`、`model`、`serial` の組で見分ける（`make` と `model` が両方空のときだけコネクタ名を使う）。
- **モニター構成ごとに記録する**: `session.json` は有効なモニターの組（トポロジ）ごとに配置を持つ。kanshi で無効にしたモニターも `Outputs` の応答に `current_mode: null` で残るので（`khimoo/niri@84e17c94`）、`current_mode` が null でないモニターだけを有効とみなす。保存ではいまの組の記録だけを差し替え、別の組（1画面、2画面、外部モニターをつないだノート PC など）の記録は残す。復元ではいまの組とちょうど同じ組の記録だけを使う。有効なモニターが1台も無い瞬間は保存も復元もしない。`version` 1 のファイルは、ウィンドウを記録したモニターだけで1つの組とみなして読む。
- **ログイン中の構成の切り替え**: `khimoo/niri@84e17c94` の `remove_output` は、外したモニターのオーバーレイのウィンドウを残りのモニターのオーバーレイの末尾へ1列に1つずつ移し、`add_output` でも元のモニターへ戻さない。通常のワークスペースは `original_output` で元のモニターへ戻る。そこで `run` は、`WorkspacesChanged` に載るワークスペースの出力名の組が変わったら構成の切り替えとみなし、予定していた保存を取り消して `--topology-settle` 秒（既定 0.5 秒）待つ。保存を取り消さないと、寄せ集められたオーバーレイでその構成の記録を上書きする。待ったあとの組に記録があれば、オーバーレイだけを並べ直す。すでに記録どおりなら何も送らない。並べ直したあとは、オーバーレイが閉じていたら閉じて、通常のワークスペースでフォーカスしていたウィンドウにフォーカスを戻す。記録の無い組では並べ直さず、その後の保存で記録を作る。イベントは順に読むので、0.3 秒ほどの瞬断で同じ組に戻った場合も途中の組の変化を検知し、並べ直す。
- **ローカルの状態として持つ**: ウィンドウの並びは使っているうちに変わる状態なので、リポジトリにも [Dev モード](../howtouse/dotfiles-mode.md) にも置かない。ファイルは一時ファイルに書いてから `rename` で置き換え、mode は `0600` にする。
- **空の状態で上書きしない**: ログアウト時の Niri は、サービスが止まる前にウィンドウを閉じる。ウィンドウが1つも無い状態は保存しないので、前回の配置が消えない。
- **ログイン時に1回だけ戻す**: `niri-session-restore.service` は `niri.service` の `Wants=` から起動し、`run` で復元してから保存を続ける。`systemd.user.services` に置くと Home Manager の `sd-switch` が `switch` のたびに起動し直して並べ直すので、`xdg.configFile` で unit を置く。`ConditionEnvironment=NIRI_SOCKET` で、ローカルの Niri のセッションだけで動く。`After=kanshi.service` で、kanshi があるホストでは kanshi の起動後に始める。kanshi は最初のプロファイルを起動後に当てるので、ウィンドウを待ったあと、並べ直す直前に有効なモニターを取り直して使う記録を選ぶ。待っている間に組が変わっていたら、オーバーレイもその組の記録で並べ直す。
- **起動と待ち合わせ**: 通常のワークスペースのアプリは、開いている数が保存した数より少ない分だけ `Spawn` で起動する。EventStream でウィンドウの開閉を追い、起動したアプリと最初から開いていたアプリがそろってから `--settle` 秒待つ。`--wait-timeout` 秒（既定 25 秒）たってもそろわなければ、開いているウィンドウだけを並べる。`run` はオーバーレイを待ち合わせの対象にせず、待ち合わせの前に `align_overlay` で開いている分を並べる。手動の `restore --wait` だけは、オーバーレイのウィンドウもそろうまで待ってから全体を並べる。
- **遅れて開いたオーバーレイのウィンドウ**: `run` は、オーバーレイを並べたときに割り当てられなかった記録を、待ち合わせの EventStream と、その後に保存を続ける EventStream で待つ。待ち合わせに含めると、開かないアプリがあるたびにほかのオーバーレイのウィンドウまで `--wait-timeout` 秒待たされるので、ウィンドウごとに置く。記録に合うウィンドウがオーバーレイに現れたら（`WindowOpenedOrChanged` か、つなぎ始めの `WindowsChanged`。Hub のように開いたあとでタイトルが合う場合も含む）、そのウィンドウだけを動かす。記録で同じ列にあったウィンドウの列があれば `ConsumeWindowIntoColumn` で入れて `MoveWindowUp` で記録の順に上げ、無ければ記録で直前にあった列の右（無ければ直後にあった列の左）へ `MoveColumnToIndex` で置いて、その列の表示と幅を設定する。ほかの列の順と幅は設定しないので、ログイン後にユーザーが変えた並びは戻らない。通常のワークスペースから移されてきたウィンドウは対象にしない。動かしたあとはオーバーレイの開閉とフォーカスを元に戻す。まだ現れていない記録は、自動保存のときにいまの配置へ同じ規則で書き足すので、ほかのウィンドウの変更を保存しても消えない。ログイン時に割り当てたウィンドウを閉じると、記録は書き足さず保存から消える。置くのと書き足すのは、いまのモニターの組が記録を作った組と同じときだけ行う。組が変わって「ログイン中の構成の切り替え」が並べ直すと、その組の記録のうち、切り替え前にもまだ開いていなかったウィンドウの記録を待つ対象に引き継ぐ。記録の無い組では引き継ぎ先が無いので、待っている記録をそのまま持ち越す。こうしないと、瞬断して同じ組に戻ったあとの保存で、まだ開いていないウィンドウの記録が消える。手動の `save` は待っている記録を知らないので書き足さない（次の自動保存で書き足される）。
- **並べ直す手順**: 保存したウィンドウに、いまあるウィンドウを1つずつ割り当てる（同じワークスペース、同じモニターの順に優先）。通常のワークスペースのウィンドウは `MoveWindowToMonitor` と `MoveWindowToWorkspace`（名前があれば名前、無ければ `idx`）で移し、オーバーレイのウィンドウは `MoveWindowToMonitor` で別のモニターのオーバーレイへ移す。フローティングとタイルを切り替え、保存した列と中身が一致しない複数ウィンドウの列から、下のウィンドウを `ExpelWindowFromColumn` で1つずつ出す。最後に列ごとに、先頭のウィンドウの列を `MoveColumnToIndex` で目的の位置に置き、残りのウィンドウの列をその右隣に移して `ConsumeWindowIntoColumn` で取り込み、表示、高さ、幅を設定する。既に正しい列は取り込みを飛ばすので、2回実行しても同じ配置になる。
- **オーバーレイの開閉**: Niri はオーバーレイが開いている間の `MoveWindowToWorkspace` を無視するので（`335b91aa` の `src/input/mod.rs`）、先にオーバーレイを閉じて通常のワークスペースを並べ、次にオーバーレイを並べる。オーバーレイのウィンドウへの `FocusWindow` はオーバーレイを開くので、実行前に閉じていたら最後に `CloseOverlay` で閉じ、開いていたらハブにフォーカスを戻す。
- **保存の間隔**: `run` は EventStream のワークスペースとウィンドウの変化が2秒落ち着いたら保存する。内容が前回と同じなら書かない。EventStream が切れても Niri が動いていればつなぎ直し、Niri が終わればサービスも終わる。
