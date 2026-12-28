# kitty の設計

使い方: [kitty](../howtouse/cli-tools/kitty.md)
実装: [kitty.home.nix](../../props/gui/kitty.home.nix)、[kitty_scrollback.home.nix](../../props/gui/kitty_scrollback.home.nix)、[kitty.conf](../../props/gui/kitty.conf)

## 端末とキー

端末は kitty を使い、1 つのウィンドウを 1 つのシェルとして扱う。端末を並べるのは Niri に任せ、キーは kitty の既定のまま使う。足すのは、今のディレクトリで新しいウィンドウを開く `Ctrl+Shift+N` だけ（[ウィンドウとキーの役割分担](./window-model.md)）。

tmux は使わない。セッションの永続化と再接続が要らず、配置を管理する層が増えるため。

## 遠隔操作

kitty の遠隔操作は、kitty-scrollback.nvim が画面の読み取りとシェルへの貼り付けに使うので、有効にする。

- `allow_remote_control` は `socket-only` にする。端末に届いた制御文字列からの操作を拒むので、SSH 先のホストや表示したファイルは kitty を操作できない。
- ソケットは、本人だけが読める `$XDG_RUNTIME_DIR` に置く。

残る制限として、kitty から起動したプロセスは `KITTY_LISTEN_ON` を継ぐ。同じユーザーのプロセスなら、このソケットを通して、その kitty のすべてのウィンドウにキー入力を送れる。

## 日本語入力

「kitty は Wayland で IME が動かない」という記述が検索の上位に出るが、2021 年の Debian bug #990316 によるもので、今は当たらない（`wayland_enable_ime` は既定で有効）。

### IME にカーソルの行を渡すパッチ

kitty 0.49.1 は Wayland の text-input-v3 で「端末です」（`CONTENT_PURPOSE_TERMINAL`）しか伝えず、カーソルの前後の文字（surrounding text）を送らない。
Meltype（[japanese_input.home.nix](../../props/desktop/input/japanese_input.home.nix)）は、キャレットの前が読めない端末を英数のコードの行として扱うので、Claude Code・Codex の「> 」の入力行も日本語にならない。
そこで [overlays/temporary-patches.nix](../../overlays/temporary-patches.nix) で kitty にパッチを当て、macOS 版が使っている `screen_ime_text_around_cursor` の結果を `set_surrounding_text` で送る。
送るのは、ウィンドウに入ったとき・キーや IME の更新のとき・描き直したとき（TUI が「> 」を描いた後にも届くように）で、前回と同じなら送らない。
kitty は `delete_surrounding_text` を処理しないので、Meltype のアドオン側で端末では確定し直さない（`props/desktop/input/meltype/terminal-no-delete.patch`）。
上流の kitty が Wayland でも送るようになったら、overlay を外す。

## スクロールバック

kitty はスクロールバックの検索も vi 風の選択も持たないので、[kitty-scrollback.nvim](https://github.com/mikesmithgh/kitty-scrollback.nvim) で Neovim に開く。
`scrollback_pager` を Neovim に向けるだけの方法と違い、選んだ文字列を編集してシェルに戻せる。

プラグインは、kitty が Neovim を起動するときに自分を runtimepath に足す。lazy.nvim の spec は要らない。

直前のコマンドの出力を開くには、シェル統合（`shell_integration`）が要る。
nixpkgs の kitty 0.51.1 は既定が `enabled no-rc` で、bash には統合が読み込まれない。
`enabled` にすると、プロンプトを描くたびにカーソルが縦棒に変わり、bash の vi モードのブロックのカーソルが消える。そこで `no-cursor` を指定する。

## 設定の置き方

`kitty.conf` は `dotfiles-mode` 経由の symlink とし、既定は Nix store、[Dev モード](../howtouse/dotfiles-mode.md) で `kitty` を ON にしたときだけリポジトリの checkout を直接指す。キー割当ての調整は Dev モード ON なら rebuild なしで試せ、通常時はリモート更新でもズレない。

フォント名は `kitty` が `font.conf` に生成し、`kitty.conf` から `include` で取り込む。kitty に設定を足す機能は、`~/.config/kitty/features/<機能の名前>.conf` を自分で置く。`kitty.conf` は `globinclude features/*.conf` でまとめて読むので、機能の名前を知らない。スクロールバックの連携（`kitty_scrollback`）がこの形で、`kitty` と `neovim` に依存する。
2 つの機能が同じキーを割り当てても、Nix の評価では止まらない。今は足す機能が 1 つだけなので、検査の仕組みは持たない。キーを割り当てる機能が増えたら、`local.niri_config` と同じように寄与を集めて検査する。

kitty の `include` は symlink の指す先ではなく、設定ファイルが置かれた場所（`~/.config/kitty/`）を
基準に解決するので、リポジトリへの symlink と Nix の生成物を同じディレクトリに共存させられる。

フォント定義（`plemoljp-nf` / "PlemolJP Console NF"）は [fonts.nix](../../props/gui/fonts.nix) の
`terminal_font` にまとめる。Kitty はこの関数に Home Manager の `fonts.fontconfig.defaultFonts` を渡し、等幅フォントの先頭を使う。
