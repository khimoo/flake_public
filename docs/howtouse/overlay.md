# オーバーレイを使う

設計: [Niri のセッション](../architecture/niri.md#オーバーレイにハブとアプリをカードで並べる)
実装: [qml_overlay.star](../../config/elements/qml_overlay.star) / [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) / 本体は flake の入力 `qml-overlay-compositor`（公開前は `/home/pomu/sagyo/qml-overlay-compositor` の checkout）

## 開く、閉じる

`Super` 単押しか `Mod+D` で、全画面のオーバーレイを開閉します（`qml-overlay-ctl toggle`）。
Hub カードが表示できる状態なら、開くと Hub の検索欄にそのまま入力できます。
開いている間は、カードのない背景を左クリックするか、カードの外にフォーカスがある状態で `Esc` を押すと閉じます。
ハブのカードの中で `Esc` を押したときと、ハブからアプリやウィンドウを開いたときも閉じます。

ハブから開くアプリ、ファイル、端末、ダイアログ（Bitwarden の解錠など）は、オーバーレイの中ではなく外側の Niri に開きます。

## カード

`Mod+Tab` で次のカードへ、`Mod+Shift+Tab` で前のカードへキーボードフォーカスを移します（`qml-overlay-ctl focus-next` / `focus-prev`）。移動先のカードは最前面に出ます。オーバーレイが閉じている場合は、開いて最初／最後のカードにフォーカスします。

| カード | 中身 |
|---|---|
| Hub | [Quickshell ハブ](niri.md#ハブ) を通常のウィンドウとして開いたもの |
| TwinDesk | [TwinDesk](twindesk.md) 本体のウィンドウ。接続や設定もここで操作できる |
| 付箋、Thunderbird、Discord | それぞれのアプリ。Discord は Wayland で起動する |
| 下書き | Wayland の [ng](neovim/ng.md) で従来のカードと同じ `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/draft.md` を開く |

従来の `Mod+N` のフローティング下書きは有効にしていません。以前に保存した下書きは `${XDG_STATE_HOME:-$HOME/.local/state}/ng-draft/draft.md` に残り、下書きカードには自動で移りません。

カードはウィンドウが表示されたときに作られ、閉じると消えます。起動中のアプリのために空のカードは表示しません。カードはタイトルバーのドラッグで動かし、縁のドラッグで大きさを変えます。
配置はウィンドウの `app_id` をキーに `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/layout.json` に保存します。旧設定のカード ID が `app_id` と違う場合は、配置が引き継がれません。`qml-overlay-ctl reset-layout` で自動配置に戻り、`qml-overlay-ctl reclaim` で外したモニターにあったカードを今の画面に移します。

TwinDesk、付箋、Thunderbird、Discord はオーバーレイが起動します。外側の Niri で二重起動しないよう、ログイン時の autostart と `nirinit` の復元から外しています。TwinDesk の「Open at login」もオフにしておきます。
外側で先に起動している単一インスタンスのアプリは、内側から起動してもカードに出ません。その場合は外側のアプリを終了してから `systemctl --user restart qml-overlay-compositor.service` を実行します。TwinDesk はウィンドウを閉じてもトレイに残るので、トレイメニューから終了します。

## 通知

通知サーバーは外側の Niri に常駐する `quickshell-notifications.service` です。オーバーレイを閉じていても、右上にポップアップが出ます。
ハブのカードの `Notify` タブは、このサービスが `$XDG_RUNTIME_DIR/qs-hub-notify/state.json` に書いた履歴を表示し、既読、削除、おやすみモードの操作を `qs-hub-notify-ctl` で送ります。

## 設定を変更する

起動するアプリは [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) に書きます。既定は Nix store を参照し、[Dev モード](dotfiles-mode.md) の `Overlay` を ON にすると checkout を参照します。
Dev モードを切り替えてもオーバーレイは自動では読み直しません。カードのアプリも起動し直すことになるので、`systemctl --user restart qml-overlay-compositor.service` を自分で実行します。

`qml-overlay-compositor` 本体を更新するときは、その checkout でコミットしてから `nix flake update qml-overlay-compositor` を実行します。コミットしていない変更は読み込まれません。
GitHub に公開した後は、[flake.nix](../../flake.nix) の `qml-overlay-compositor.url` を `github:khimoo/qml-overlay-compositor` に替えて同じコマンドを実行します。

## 全画面のハブに戻す

[desktop.star](../../config/elements/desktop.star) の `requires` の `qml_overlay` を `quickshell_hub` に替えて `switch` します。
ハブが通知も受ける常駐サービス（`quickshell-hub.service`）に戻り、TwinDesk のトレイ起動、付箋、Thunderbird、Discord の autostart も戻ります。

## 適用後に確認する

```sh
systemctl --user status qml-overlay-compositor.service quickshell-notifications.service
journalctl --user -b -u qml-overlay-compositor.service -u quickshell-notifications.service
qml-overlay-ctl status
```

`Super` 単押しで開き、クリックせずに Hub の検索欄へ入力できることを確かめます。`Tab` で検索欄からフォーカスを移してから `Super` で閉じ、もう一度 `Super` で開いたときも、クリックせずに検索欄へ入力できることを確かめます。
`Mod+Tab` / `Mod+Shift+Tab` でカードを切り替え、Hub に戻ったときも検索欄へ入力できることを確かめます。

各カードにアプリが入ること、カードの中で日本語を入力できること、オーバーレイを閉じた状態で `notify-send test` のポップアップが右上に出ること、ハブの `Notify` タブに同じ通知が並ぶことも確かめます。
