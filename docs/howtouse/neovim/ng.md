# ng で Neovim を開く

kitty で対象プロジェクトに移動して `ng .` を実行する。GUI ウィンドウが開くと端末にプロンプトが戻るため、Alt+Tab で kitty に戻って別のコマンドを実行できる。シェルの direnv 環境も引き継ぐ。

## GUI 内でプロジェクトを変える

`<leader>p` で `~/sagyo` 配下の Git リポジトリを選択する。Enter で Neovim の cwd を変更する。direnv の環境は非同期に更新され、完了すると動作中の LSP を再起動する。以降の `<leader>ff` と `<leader>fg` は変更後の cwd を使う。

`.envrc` がないプロジェクトでは、前のプロジェクトの direnv 環境を解除する。未承認の `.envrc` がある場合は、そのディレクトリで `direnv allow` した後、Neovim で `:DirenvReload` を実行する。

別プロジェクトのバッファは同じ Neovim に残る。異なるプロジェクトの LSP や作業環境を同時に利用する場合は、それぞれのディレクトリから `ng .` を起動する。

## ファイルを並べる

`Ctrl+Shift+N` を押すと、今のディレクトリで ng がもう 1 つ開く。`<leader>ff` でファイルを選び、ウィンドウの間は [Niri](../niri.md) の `Super+h` / `Super+l` で移動する。

ウィンドウごとに別の Neovim が動くので、未保存の変更は共有しない。差分を色分けして見るときや、未保存の 1 つのファイルの 2 か所を見るときは、Neovim の分割（`Ctrl+w v`）を使う。

`ng-remote` のウィンドウから開いた ng には、リモート側の変更の自動更新が付かない。必要なときは `ng-remote` をもう一度実行する。

設定: [ng.lua](../../../props/editor/ng.lua)（ng で開いた Neovim だけに効く）
設計: [ウィンドウとキーの役割分担](../../architecture/window-model.md)

## 入力とコピペ

ng では fcitx5 の IME（Meltype、[japanese_input.home.nix](../../../props/desktop/input/japanese_input.home.nix)）を使い、skkeleton のキーマップは読み込まない。kitty 上の Neovim は従来どおり Ctrl+J で skkeleton を使う。

Meltype はローマ字を打つだけで英語と日本語を見分け、内蔵の辞書と Zenzai でかな漢字に変換する。日本語と英数を手動で切り替えるときは **左 Alt+Space** を押す（[キーボード設定](../keyboard-layers.md)）。左 Alt+バッククォートはウィンドウ選択、右 Alt はアクセント入力に使う。

IME がオンの間は Neovim の補完が止まる。コードを書くときは **Ctrl+Space** で IME をオフにする（[補完](./completion.md#補完候補が表示されない場合)）。

設定と学習データは `~/.local/share/Meltype` にある。fcitx5 の入力メソッドの一覧（`~/.config/fcitx5/profile`）は [japanese_input.home.nix](../../../props/desktop/input/japanese_input.home.nix) で宣言している。Home Manager が `~/.config/fcitx5` を丸ごと読み取り専用のリンクにするので、`fcitx5-configtool` で変えた設定は保存されない。変えるときは japanese_input.home.nix を直して switch する。

ng の `y` / `p` は OS クリップボード（Wayland は wl-clipboard、X11 は xclip）につながる。外部から貼り付けるときは Ctrl+Shift+V も使える。

## ほかのプログラムからエディタとして開く

`gui_editing` を選んだホストでは `$EDITOR` と `$VISUAL` が `ng-edit` になり、git のコミットメッセージや、Claude Code・agy・[bash](../cli-tools/shell-tools.md#bash) の Ctrl+G も ng のウィンドウで開く。ウィンドウを閉じると呼び出し元に戻る。SSH 越しや仮想コンソールなど Wayland の画面が無いときは、端末の nvim（日本語は skkeleton）で開く。設定は [gui_editing.home.nix](../../../props/editor/gui_editing.home.nix) と `props/editor/ng-edit.sh`。

## 下書きと遠隔編集

Niri で下書きを開くには `Mod+G`（`niri-draft`、[niri_draft.home.nix](../../../props/desktop/niri/niri_draft.home.nix)）を使う。毎回新しい一時 Markdown ファイル（`/tmp/draft-<日時>-<PID>.md`）がフローティングウィンドウで開き、`:wq` で保存して閉じると内容がクリップボードに入る。デスクトップの `~/sagyo` 配下を sshfs 越しに開くには `ng-remote`（[sshfs.md](../sshfs.md)）を使う。通常の `ng .` は引き続き使える。
