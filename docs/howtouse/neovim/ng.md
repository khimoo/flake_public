# ng で Neovim を開く

kitty で対象プロジェクトに移動して `ng .` を実行する。GUI ウィンドウが開くと端末にプロンプトが戻るため、Alt+Tab で kitty に戻って別のコマンドを実行できる。シェルの direnv 環境も引き継ぐ。

## GUI 内でプロジェクトを変える

`<leader>p` で `~/sagyo` 配下の Git リポジトリを選択する。Enter で Neovim の cwd を変更する。direnv の環境は非同期に更新され、完了すると動作中の LSP を再起動する。以降の `<leader>ff` と `<leader>fg` は変更後の cwd を使う。

`.envrc` がないプロジェクトでは、前のプロジェクトの direnv 環境を解除する。未承認の `.envrc` がある場合は、そのディレクトリで `direnv allow` した後、Neovim で `:DirenvReload` を実行する。

別プロジェクトのバッファは同じ Neovim に残る。異なるプロジェクトの LSP や作業環境を同時に利用する場合は、それぞれのディレクトリから `ng .` を起動する。

## 入力とコピペ

ng では fcitx5 の IME（Meltype、[japanese_input.star](../../../config/elements/japanese_input.star)）を使い、skkeleton のキーマップは読み込まない。kitty 上の Neovim は従来どおり Ctrl+J で skkeleton を使う。

Meltype はローマ字を打つだけで英語と日本語を見分け、Mozc と Zenzai でかな漢字に変換する。日本語と英数を手動で切り替えるときは **左 Alt+Space** を押す（[キーボード設定](../keyboard-layers.md)）。左 Alt+バッククォートはウィンドウ選択、右 Alt はアクセント入力に使う。

設定と学習データは `~/.local/share/Meltype` にある。fcitx5 の入力メソッドの一覧（`~/.config/fcitx5/profile`）は [japanese_input.star](../../../config/elements/japanese_input.star) で宣言している。Home Manager が `~/.config/fcitx5` を丸ごと読み取り専用のリンクにするので、`fcitx5-configtool` で変えた設定は保存されない。変えるときは japanese_input.star を直して switch する。

ng の `y` / `p` は OS クリップボード（Wayland は wl-clipboard、X11 は xclip）につながる。外部から貼り付けるときは Ctrl+Shift+V も使える。

## 常駐フローティング下書き

Niri 上では `Mod+N`（`niri-ng-draft`、[niri_ng_draft.star](../../../config/elements/niri_ng_draft.star)）で、右下寄せ・小さめサイズのフローティング `ng` を出し入れできる。

- **トグル動作**: 未起動なら `${XDG_STATE_HOME:-$HOME/.local/state}/ng-draft/draft.md` を開き、表示中（フォーカス中）なら同じ出力の一番下の空ワークスペースへ退避する。別ワークスペースや別モニターにあるときは現在のワークスペースへ呼び戻してフォーカスする。
- **背後の資料を見やすくする**: `Mod+Alt+V` 等でフォーカスを外すとウィンドウが半透明（`opacity 0.45`）になり、フォーカスを戻すと不透明（`1.0`）に戻る。資料と重ならずに並べて書きたいときは `Mod+V` でタイル化し、そのまま `Mod+N` で隠すと自動でフローティングに戻して退避する。
- **保存とクリア**: トグルで隠している間はプロセスが常駐するため、保存しなくても内容は残る。自動保存は入れていないので、再ログイン後も残したいときだけ `:w` で保存する。白紙から書き直したいときは `ggdG` か `:q!` で閉じ直す。

設定（キー、サイズ、透過率）は [niri_ng_draft.star](../../../config/elements/niri_ng_draft.star)、トグル処理は [ng-draft.py](../../../modules/home-manager/gui/niri/ng-draft.py) にある。通常の `ng .` とは環境変数 `SDL_APP_ID=ng-draft` と Neovim の `titlestring=ng-draft` で区別する。
