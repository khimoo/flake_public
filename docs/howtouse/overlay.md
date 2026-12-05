# オーバーレイを使う

設計: [Niri のセッション](../architecture/niri.md#オーバーレイにハブとアプリをカードで並べる)
実装: [qml_overlay.star](../../config/elements/qml_overlay.star) / [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) / [draft](../../modules/home-manager/gui/draft/) / 本体は flake の入力 `qml-overlay-compositor`（公開前は `/home/pomu/sagyo/qml-overlay-compositor` の checkout）

## 開く、閉じる

`Super` 単押しか `Mod+D` で、全画面のオーバーレイを開閉します（`qml-overlay-ctl toggle`）。
Hub カードが表示できる状態なら、開くと Hub の検索欄にそのまま入力できます。
開いている間は、カードのない背景を左クリックするか、カードの外にフォーカスがある状態で `Esc` を押すと閉じます。
ハブのカードの中で `Esc` を押したときと、ハブからアプリやウィンドウを開いたときも閉じます。

ハブから開くアプリ、ファイル、端末、ダイアログ（Bitwarden の解錠など）は、オーバーレイの中ではなく外側の Niri に開きます。

## カード

`Mod+Tab` と `Mod+Shift+Tab` で、カードを直近に使った順（Alt+Tab と同じ順）に巡回し、キーボードフォーカスを移します（`qml-overlay-ctl focus-next` / `focus-prev`）。移動先のカードは最前面に出ます。`Mod` を押したまま `Tab` を重ねると、さらに前に使ったカードへ進みます。`Mod` を離すと選択が確定し、そのカードが最も最近使ったカードになります。オーバーレイが閉じている場合は、開いて最も最近使ったカード（`Mod+Shift+Tab` では最も昔に使ったカード）にフォーカスします。

| カード | 中身 |
|---|---|
| Hub | [Quickshell ハブ](niri.md#ハブ) を通常のウィンドウとして開いたもの |
| TwinDesk | [TwinDesk](twindesk.md) 本体のウィンドウ。接続や設定もここで操作できる |
| 付箋、Thunderbird、Discord | それぞれのアプリ。Discord は Wayland で起動する |
| Slack | 入れ子のコンポジタに Wayland ネイティブで起動する Slack |
| Media Pinboard | 画像・動画・ファイルを並べておくボード。`Ctrl+O` でファイルを追加する |
| 下書き | `draft` コマンド。Wayland の [ng](neovim/ng.md) で `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/draft.md` を開く |

従来の `Mod+N` のフローティング下書きは有効にしていません。以前に保存した下書きは `${XDG_STATE_HOME:-$HOME/.local/state}/ng-draft/draft.md` に残り、下書きカードには自動で移りません。

下書きの ng では、`:q` と `:wq`（`:x` と `!` 付きも同じ）でウィンドウを閉じず、ファイルを保存してオーバーレイを閉じます。ng を本当に終了するときは `:wqa` を使います。この動作は `draft` から起動した ng だけのもので、`ng .` で開く通常の ng には影響しません。

カードはウィンドウが表示されたときに作られ、閉じると消えます。起動中のアプリのために空のカードは表示しません。カードはタイトルバーのドラッグで動かし、縁のドラッグで大きさを変えます。
配置はウィンドウの `app_id` をキーに `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/layout.json` に保存します。旧設定のカード ID が `app_id` と違う場合は、配置が引き継がれません。`qml-overlay-ctl reset-layout` で自動配置に戻り、`qml-overlay-ctl reclaim` で外したモニターにあったカードを今の画面に移します。

TwinDesk、付箋、Thunderbird、Discord、Slack はオーバーレイが起動します。外側の Niri で二重起動しないよう、ログイン時の autostart と `nirinit` の復元から外しています。TwinDesk の「Open at login」もオフにしておきます。
外側で先に起動している単一インスタンスのアプリは、内側から起動してもカードに出ません。その場合は外側のアプリを終了してから、Hub のピルで起動するか `systemctl --user restart qml-overlay-compositor.service` を実行します。TwinDesk はウィンドウを閉じてもトレイに残るので、トレイメニューから終了します。Slack のブラウザ認証では、ブラウザで `slack://` リンクを開く前にカード側の Slack を起動しておきます。

## アプリを起動、終了する

Hub のカードの右の列にある「オーバーレイ」欄に、オーバーレイが起動するアプリ（Hub 自身を除く）がピルで並びます。動いているアプリのピルは色が付きます。
ピルを押すと、止まっているアプリは起動し、動いているアプリは終了します。終了した後もう一度押すと起動し直せるので、ウィンドウを閉じたアプリ（`:wqa` で終了した下書きなど）を戻すときに使います。
ピルを押して終了したアプリは、オーバーレイを再起動するまで自動では起動しません。

端末からは同じ操作を `qml-overlay-ctl apps`（一覧と状態を JSON で表示）と `qml-overlay-ctl toggle-app <name>` で行えます。`<name>` は [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) の `ManagedApp` の `name` です（例: `slack`、`qml-media-pinboard`）。Hub の `name` は `hub` なので、Hub を起動し直すときは端末から `qml-overlay-ctl toggle-app hub` を 2 回実行します。

## 通知

通知サーバーは外側の Niri に常駐する `quickshell-notifications.service` です。オーバーレイを閉じていても、右上にポップアップが出ます。
ハブのカードの `Notify` タブは、このサービスが `$XDG_RUNTIME_DIR/qs-hub-notify/state.json` に書いた履歴を表示し、既読、削除、おやすみモードの操作を `qs-hub-notify-ctl` で送ります。

## 設定を変更する

起動するアプリは [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) に書きます。既定は Nix store を参照し、[Dev モード](dotfiles-mode.md) の `Overlay` を ON にすると checkout を参照します。
Dev モードを切り替えてもオーバーレイは自動では読み直しません。カードのアプリも起動し直すことになるので、`systemctl --user restart qml-overlay-compositor.service` を自分で実行します。

`qml-overlay-compositor` 本体を更新するときは、その checkout でコミットしてから `nix flake update qml-overlay-compositor` を実行します。コミットしていない変更は読み込まれません。
GitHub に公開した後は、[flake.nix](../../flake.nix) の `qml-overlay-compositor.url` を `github:khimoo/qml-overlay-compositor` に替えて同じコマンドを実行します。
Media Pinboard も `/home/pomu/sagyo/qml-media-pinboard` のローカル checkout から取得します。その checkout でコミットした後、`flake_public` で `nix flake update qml-media-pinboard` を実行します。別のホストでビルドする場合は、同じパスに固定したコミットを含む checkout が必要です。

## 全画面のハブに戻す

[desktop.star](../../config/elements/desktop.star) の `requires` の `qml_overlay` を `quickshell_hub` に替えて `switch` します。
ハブが通知も受ける常駐サービス（`quickshell-hub.service`）に戻り、TwinDesk のトレイ起動、付箋、Thunderbird、Discord の autostart も戻ります。Slack は自動起動しないので、必要なときに通常のランチャーから開きます。

## 適用後に確認する

```sh
systemctl --user status qml-overlay-compositor.service quickshell-notifications.service
journalctl --user -b -u qml-overlay-compositor.service -u quickshell-notifications.service
qml-overlay-ctl status
```

`Super` 単押しで開き、クリックせずに Hub の検索欄へ入力できることを確かめます。`Tab` で検索欄からフォーカスを移してから `Super` で閉じ、もう一度 `Super` で開いたときも、クリックせずに検索欄へ入力できることを確かめます。
`Mod+Tab` / `Mod+Shift+Tab` でカードを切り替え、Hub に戻ったときも検索欄へ入力できることを確かめます。
下書きのカードで `:wq` を実行し、オーバーレイが閉じて `draft.md` が保存されることと、もう一度開いたときに下書きのカードが残っていることを確かめます。
Hub の「オーバーレイ」欄で Slack と Media Pinboard のピルを押し、それぞれのカードが消えてピルの色が戻ることと、もう一度押すとカードが戻ることを確かめます。

各カードにアプリが入ること、カードの中で日本語を入力できること、オーバーレイを閉じた状態で `notify-send test` のポップアップが右上に出ること、ハブの `Notify` タブに同じ通知が並ぶことも確かめます。
