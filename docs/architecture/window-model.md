# ウィンドウとキーの役割分担

使い方: [Niri](../howtouse/niri.md) / [kitty](../howtouse/cli-tools/kitty.md) / [ng](../howtouse/neovim/ng.md)
実装: [config.kdl](../../props/desktop/niri/config.kdl)、[kitty.conf](../../props/gui/kitty.conf)、[keymaps.lua](../../props/editor/neovim/config/lua/config/keymaps.lua)、[ng](../../props/editor/ng/)

## 役割

場所を持つのは Niri だけにする。kitty はコマンドを動かし、Neovim は文章を編集する。

| したいこと | 手段 |
|---|---|
| 見えているウィンドウへ移る | `Super` と方向（Niri） |
| 見えていないファイルや文字列を呼び出す | Neovim の `<leader>`（Space）から名前で探す |
| 同じ場所でもう 1 つ開く | `Ctrl+Shift+N`（kitty、ng） |
| 目の前のものを操作する | そのアプリの既定のキー |

kitty のタブと分割、Neovim のタブと分割は、既定のキーのまま残すが、場所としては使わない。端末やファイルを並べるときは、ウィンドウを増やして Niri に配置させる。
Neovim の分割は、差分の表示や、未保存の 1 つのファイルの 2 か所を見るときのように、同じ Neovim の中でないとできないことに使う。

既定のキーは Niri の無い会社 PC でもそのまま使えるので、ホストごとの違いも要らない。独自のキーは、上の役割に要るものだけを足す。

## ng の Ctrl+Shift+N

ng は Ctrl や Alt と英字を一緒に押したとき、Shift を外して Neovim に送る。Neovim からは `Ctrl+N` と区別できないので、[1 行のパッチ](../../props/editor/ng/shift-letter.patch)で Shift も送る。
割り当ての無い `<C-S-n>` を、Neovim 0.12.7 は `<C-n>` として扱う。
配布されているバイナリにはパッチを当てられないので、ng はソースからビルドする。上流が Shift を送るようになったらパッチを外す。

ウィンドウごとに Neovim が別に動くので、言語サーバーもウィンドウの数だけ起動する。
Rust のウィンドウを増やしてメモリが足りなくなったら、[lspmux](https://codeberg.org/sunshowers/lspmux) で 1 つの rust-analyzer を共有できる。nixpkgs の lspmux 0.3.0 と素の Neovim 2 つでは共有できた。rustaceanvim 5.26.0 が自動で探すのは改名前の `ra-multiplex` なので、使うときは接続先を指定する。

## 採用しなかった案

kitty に `Ctrl+a` から始まる独自のキー体系を置き、smart-splits.nvim で Neovim と kitty の分割を同じキーで行き来する案。次の理由で退けた。

- Niri、kitty、Neovim が別々に配置を管理し、どこに何があるかを 3 か所で覚えることになる。
- 同じキーの働きが、kitty の中の Neovim と ng で変わる。`Ctrl+a x` は kitty では分割を閉じ、ng では数値を増やして 1 文字消す。
- kitty が `Ctrl+l` や `Ctrl+k` を取るので、シェルに届かない。
- kitty から起動した ng は `KITTY_LISTEN_ON` を継ぐので、smart-splits の v2 は ng を kitty の中の Neovim とみなし、`Alt+h/j/k/l` で起動元の kitty の分割を動かそうとする。
