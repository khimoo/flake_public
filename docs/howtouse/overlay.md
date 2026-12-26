# オーバーレイを使う

設計: [Niri のセッション](../architecture/niri.md#オーバーレイにハブとアプリを置く)
実装: [niri_overlay.home.nix](../../props/desktop/niri/niri_overlay.home.nix) / [overlay.qml](../../props/desktop/panels/hub/overlay.qml) / [draft](../../props/desktop/niri/draft/) / Niri と Media Pinboard の取得元は [flake.nix](../../flake.nix)

## 開く、閉じる

| キー | 動作 |
|---|---|
| `Super` 単押し | オーバーレイが閉じているときは、オーバーレイを開いて Hub にフォーカスする。開いているときは、どのウィンドウにフォーカスがあっても通常のワークスペースへ戻る |
| `Mod+D` | 全モニターのオーバーレイをまとめて開閉する。開くと、オーバーレイで最後に使っていたウィンドウに戻る |

Hub にフォーカスが移ると、検索欄にそのまま入力できます。
開いている間は、ウィンドウのない背景を左クリックしても閉じます。
Hub の中で `Esc` を押したときと、Hub から通常のワークスペースのウィンドウを開いたときも閉じます。
ワークスペースを切り替えたときと、Overview を開いたときも閉じます。

## 新しいウィンドウが開く層

新しいウィンドウは、いま見えている層に開きます。オーバーレイを開いていればオーバーレイに、閉じていれば今のワークスペースに出ます。アプリごとの指定はありません。次の場合だけ、見えている層と違う層に開きます。

- ダイアログなど親のあるウィンドウは、親と同じ層に開きます。
- `open-on-workspace` を書いたアプリは、そのワークスペースに開きます。

Hub からアプリ、ファイル、ウェブ検索を開くと、Hub が先にオーバーレイを閉じるので、通常のワークスペースに開きます。
違う層に開いたウィンドウは、`Mod+Shift+D` で移します。

## ウィンドウを並べる、移す

オーバーレイはモニターごとに1つあり、通常のワークスペースと同じ横スクロールの列でウィンドウを並べます。
列の移動、幅の変更、フローティングの切り替えは通常のワークスペースと同じキー（`Mod+H` / `Mod+L` など）で行います。
オーバーレイのウィンドウはタイトルバーや `Mod` + ドラッグでは動かせません。

`Mod+Tab` と `Mod+Shift+Tab` で、全モニターのオーバーレイにあるウィンドウだけを直近に使った順に切り替えられます（`recent-windows` の `scope="overlay"`）。オーバーレイが閉じた状態から押すと直近のオーバーレイのウィンドウを選び、確定するとオーバーレイを開いてフォーカスします。`Alt+Tab` は通常のワークスペース専用です。

`Mod+Shift+D` で、フォーカス中のウィンドウをオーバーレイへ送るか、オーバーレイから今のワークスペースへ戻します。どちらの向きでも、見えている層とフォーカスがウィンドウに付いていきます。

どのウィンドウもオーバーレイに置けます。次のウィンドウは、どちらの層にあっても画面共有には映りません。

| ウィンドウ | 中身 |
|---|---|
| Hub | [Quickshell ハブ](niri.md#ハブ) を通常のウィンドウとして開いたもの。列の幅は 880 px |
| TwinDesk | [TwinDesk](twindesk.md) 本体のウィンドウ。接続や設定もここで操作できる |
| Thunderbird、Discord、Slack | それぞれのアプリ。Discord と Slack は Wayland で起動する |
| Media Pinboard | 付箋、画像、動画、ファイルを並べておく透明背景のボード。`Ctrl+O` で追加、ホイール / ピンチ / `Ctrl+=` / `Ctrl+-` / `Ctrl+0` でズーム |
| PLaMo 翻訳 | [plamo-paste](../../projects/plamo-lens/README.md#貼り付けて訳す)。コピーした文章や画像を貼り付けて訳す（nixos-desktop のみ） |
| 下書き | `draft` コマンド。Wayland の [ng](neovim/ng.md) で `${XDG_STATE_HOME:-$HOME/.local/state}/niri-overlay/draft.md` を開く |

下書きのファイルが無いときは、`draft` が以前のオーバーレイの `${XDG_STATE_HOME:-$HOME/.local/state}/qml-overlay-compositor/draft.md` を写してから開きます。
従来の `Mod+N` のフローティング下書きは有効にしていません。それより前の下書きは `${XDG_STATE_HOME:-$HOME/.local/state}/ng-draft/draft.md` に残り、自動では移りません。

下書きの ng では、`:q` と `:wq`（`:x` と `!` 付きも同じ）でウィンドウを閉じず、ファイルを保存してオーバーレイを閉じます。ng を本当に終了するときは `:wqa` を使います。この動作は `draft` から起動した ng だけのもので、`ng .` で開く通常の ng には影響しません。

Media Pinboard で付箋を新規作成または編集するときは、小さな ng ウィンドウ（`ng-pin-edit`）が Media Pinboard と同じ層にフローティングで開きます。入力モードで `Ctrl+J` を押すと skkeleton が有効になります。`:wq` で保存してウィンドウを閉じます。

## ウィンドウの配置を保存する、戻す

オーバーレイのウィンドウの並び（どのモニターか、列の順、列の中の縦の順、タブ表示、幅と高さ、フローティング）は、[通常のワークスペースと一緒に](niri.md#次のログインでウィンドウを復元する) `niri-session-restore.service` が `${XDG_STATE_HOME:-$HOME/.local/state}/niri-session/session.json` に自動で保存し、次のログインで戻します。保存のための操作は要りません。

ログイン時は、前回開いていたアプリを通常のワークスペースとオーバーレイの区別なく起動します。ウィンドウは一度今のワークスペースに開き、開いたものから1つずつ前回の位置へ移ります。起動時に更新をダウンロードした Discord のように何分か遅れて開いても、前回の位置に入ります。
開いた直後のウィンドウには Niri がフォーカスを移すので、アプリが開ききるまでは入力先に注意します。オーバーレイの開閉は変わりません。
ログアウトする前に閉じたアプリは、次のログインで起動しません。トレイにだけ残っているアプリも、ウィンドウが無ければ起動しません。
途中で並びを戻したいときは `niri-session-restore restore` を実行します。足りないアプリも起動し、開くまで待ちます。待たずに終えるときは `Ctrl+C` を押します。

配置は有効なモニターの組ごとに保存し、戻すときはいまの組で保存した配置を使います。ログイン中に kanshi などでモニターを無効にしたりつなぎ直したりすると、Niri はそのモニターのオーバーレイのウィンドウを残りのモニターへ寄せます。0.5 秒落ち着いたら、オーバーレイをその組で保存した配置へ自動で並べ直します。オーバーレイの開閉とフォーカスは変わりません。
保存していないウィンドウには触りません。同じアプリのウィンドウが複数あるときは、開いている順に割り当てます。

## アプリを起動し直す

ウィンドウを閉じたアプリ（`:wqa` で終了した下書きなど）は、Hub か端末から起動し、`Mod+Shift+D` でオーバーレイへ送ります。端末から起動すると、端末のある層に開きます。

TwinDesk の「Open at login」は、`niri-session-restore` と二重に起動しないようオフにしておきます。TwinDesk はウィンドウを閉じてもトレイに残るので、終了するときはトレイメニューを使います。Slack のブラウザ認証では、ブラウザで `slack://` リンクを開く前に Slack を起動しておきます。

`quickshell-overlay-hub.service` が再起動すると、Hub はそのとき見えている層に開きます。通常のワークスペースに出たときは、`Mod+Shift+D` でオーバーレイへ戻します。

## 通知

Hub と同じプロセス（`quickshell-overlay-hub.service`）が通知サーバーを兼ねます。オーバーレイを閉じていても、右上にポップアップが出ます。
Hub の `Notify` タブで通知を開くと、送り主のアプリがオーバーレイで動いていれば、そのアプリが自分のウィンドウを前に出すのでオーバーレイは開いたままです。それ以外のアプリなら閉じます。

## 設定を変更する

保存した配置の仕組みは [Niri のセッション](../architecture/niri.md#ウィンドウの配置を保存して戻す) に書いています。
ウィンドウルールとキーは [niri_overlay.home.nix](../../props/desktop/niri/niri_overlay.home.nix) が Niri の生成設定（`~/.config/niri/generated.kdl`）に書きます。`switch` で反映し、Niri が読み直していなければ `niri msg action load-config-file` を実行します。
Hub の QML は [Dev モード](dotfiles-mode.md) の `Hub` で checkout を参照でき、切り替えると `quickshell-overlay-hub.service` を再起動します。

Niri と Media Pinboard は、`flake.lock` に固定されたコミットを GitHub から取得します。両方を更新するには、`flake_public` で次を実行します。片方だけ更新する場合は、その入力名だけを指定します。

```sh
nix flake update niri qml-media-pinboard
```

## 全画面のハブに戻す

[desktop.dsl](../../props/desktop/desktop.dsl) の `desktop` の右辺にある `niri_overlay` を `quickshell_hub` に替えて `switch` します。
ハブが通知も受ける常駐サービス（`quickshell-hub.service`）に戻ります。

## 適用後に確認する

`switch` の後、新しい Niri を使うために一度ログインし直します。

```sh
systemctl --user status quickshell-overlay-hub.service
journalctl --user -b -u quickshell-overlay-hub.service
niri msg --json overlay-state
niri msg --json windows
```

最後のコマンドで、`org.quickshell`（Hub）、TwinDesk、Thunderbird、Discord、Slack、`draft`、`qml-media-pinboard` のウィンドウの `is_in_overlay` が `true` であることを確かめます。
`Super` 単押しで開き、クリックせずに Hub の検索欄へ入力できることを確かめます。`Tab` で検索欄からフォーカスを移してから `Super` で閉じ、もう一度 `Super` で開いたときも、クリックせずに検索欄へ入力できることを確かめます。Hub 以外のオーバーレイのウィンドウから `Super` を押すと、オーバーレイが閉じることも確かめます。
下書きで `:wq` を実行し、オーバーレイが閉じて `draft.md` が保存されることと、もう一度開いたときに下書きのウィンドウが残っていることを確かめます。
Media Pinboard で付箋を編集し、編集画面が開いてもオーバーレイが閉じないことを確かめます。

各ウィンドウの中で日本語を入力できること、オーバーレイを閉じた状態で `notify-send test` のポップアップが右上に出ること、Hub の `Notify` タブに同じ通知が並ぶことも確かめます。
