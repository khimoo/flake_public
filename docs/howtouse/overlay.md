# オーバーレイを使う

設計: [Niri のセッション](../architecture/niri.md#オーバーレイにハブとアプリをカードで並べる)
実装: [qml_overlay.star](../../config/elements/qml_overlay.star) / [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) / 本体は flake の入力 `qml-overlay-compositor`（公開前は `/home/pomu/sagyo/qml-overlay-compositor` の checkout）

headless の sway の中で、ハブのカード、TwinDesk のカード、オーバーレイを閉じた状態の通知ポップアップの表示を確認済みです。下書きカードの描画と `ng` の Wayland `text-input-v3` の有効化は、隔離した環境で確認済みです。Niri の実機での表示や Meltype による日本語変換、付箋、Thunderbird、Discord のカードは未確認です。

## 開く、閉じる

`Super` 単押しか `Mod+D` で、全画面のオーバーレイを開閉します（`qml-overlay-ctl toggle`）。
開いている間は、カードのない背景を左クリックするか、カードの外にフォーカスがある状態で `Esc` を押すと閉じます。
ハブのカードの中で `Esc` を押したときと、ハブからアプリやウィンドウを開いたときも閉じます。

ハブから開くアプリ、ファイル、端末、ダイアログ（Bitwarden の解錠など）は、オーバーレイの中ではなく外側の Niri に開きます。

## カード

| カード | 中身 |
|---|---|
| Hub | [Quickshell ハブ](niri.md#ハブ) を通常のウィンドウとして開いたもの |
| スマホ | TwinDesk が書く `$XDG_RUNTIME_DIR/twindesk-status.json` の接続先、機種、接続方式、電池、再生中のメディア |
| 付箋、Thunderbird、Discord | それぞれのアプリ。Discord は Wayland で起動する |
| 下書き | Wayland の [ng](neovim/ng.md) で従来のカードと同じ `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/draft.md` を開く |

従来の `Mod+N` のフローティング下書きは有効にしていません。以前に保存した下書きは `${XDG_STATE_HOME:-$HOME/.local/state}/ng-draft/draft.md` に残り、下書きカードには自動で移りません。

カードはタイトルバーのドラッグで動かし、縁のドラッグで大きさを変えます。
位置は `~/.local/state/qml-overlay-compositor/layout.json` に残ります。`qml-overlay-ctl reset-layout` で `shell.qml` の初期位置に戻り、`qml-overlay-ctl reclaim` で外したモニターにあったカードを今の画面に移します。

付箋、Thunderbird、Discord はオーバーレイが起動します。ログイン時の autostart と `nirinit` の復元からは外してあります。
これらは単一インスタンスのアプリなので、外側で先に起動していると、カードの中では開かずに外側のウィンドウに処理を渡します。カードに出ないときは、外側のウィンドウを閉じてから `systemctl --user restart qml-overlay-compositor.service` を実行します。

## 通知

通知サーバーは外側の Niri に常駐する `quickshell-notifications.service` です。オーバーレイを閉じていても、右上にポップアップが出ます。
ハブのカードの `Notify` タブは、このサービスが `$XDG_RUNTIME_DIR/qs-hub-notify/state.json` に書いた履歴を表示し、既読、削除、おやすみモードの操作を `qs-hub-notify-ctl` で送ります。

## 設定を変更する

カードの並びは [shell.qml](../../modules/home-manager/gui/qml-overlay/shell.qml) に書きます。既定は Nix store を参照し、[Dev モード](dotfiles-mode.md) の `Overlay` を ON にすると checkout を参照します。
Dev モードを切り替えてもオーバーレイは自動では読み直しません。カードのアプリも起動し直すことになるので、`systemctl --user restart qml-overlay-compositor.service` を自分で実行します。

`qml-overlay-compositor` 本体を更新するときは、その checkout でコミットしてから `nix flake update qml-overlay-compositor` を実行します。コミットしていない変更は読み込まれません。
GitHub に公開した後は、[flake.nix](../../flake.nix) の `qml-overlay-compositor.url` を `github:khimoo/qml-overlay-compositor` に替えて同じコマンドを実行します。

## 全画面のハブに戻す

[desktop.star](../../config/elements/desktop.star) の `requires` の `qml_overlay` を `quickshell_hub` に替えて `switch` します。
ハブが通知も受ける常駐サービス（`quickshell-hub.service`）に戻り、付箋と Thunderbird の autostart、Discord の autostart も戻ります。

## 適用後に確認する

```sh
systemctl --user status qml-overlay-compositor.service quickshell-notifications.service
journalctl --user -b -u qml-overlay-compositor.service -u quickshell-notifications.service
qml-overlay-ctl status
```

`Super` 単押しで開閉し、各カードにアプリが入ること、カードの中で日本語を入力できること、オーバーレイを閉じた状態で `notify-send test` のポップアップが右上に出ること、ハブの `Notify` タブに同じ通知が並ぶことを確かめます。
