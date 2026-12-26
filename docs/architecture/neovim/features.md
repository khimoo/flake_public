# Neovim のプラグインと外部の道具を機能として組にする

使い方: [Neovim の設定の変更](../../howtouse/neovim/README.md#設定の変更)
実装: [neovim.home.nix](../../../props/editor/neovim/neovim.home.nix)（寄与の型と合成）、[nix.lua](../../../props/editor/neovim/config/lua/config/nix.lua)、[lazy.lua](../../../props/editor/neovim/config/lua/config/lazy.lua)

外部コマンドや Nix の値を使うプラグインは、spec、道具、Lua に渡す値を 1 つの機能にまとめ、`local.neovim.<機能の名前>` へ寄与する。ファイルは、Neovim の設定ディレクトリではなく、機能のディレクトリに置く。Neovim 以外のアプリの機能も、同じ方法で Neovim の設定を足せる。
規則を DSL の右辺から外すと、spec の読み込み、Neovim の PATH に入れる道具、Lua に渡す値が一緒に外れる。プラグインと道具の対応を、コメントや人の記憶ではなくコンポーネントの参照で持つため。

外部の道具も Nix の値も使わないプラグインは `lua/plugins/` に置き、機能にしない。

## 読み込みの経路

`neovim` は集めた寄与を `~/.local/share/nvim/nix/features.lua` に書き出す。`lazy.lua` は、`lua/plugins/` を読んだ後に、機能の名前の順で spec のファイルを読む。

- spec のファイルは Nix store のパスで渡す。ファイルが無い機能は、評価で止まる。
- [Dev モード](../../howtouse/dotfiles-mode.md)で `nvim` が ON のときは、同じ checkout の中のファイルを読む。機能の spec も、基本の設定と同じように switch なしで試せるようにするため。
- spec は、lazy.nvim の関数の形の `import` で読む。`dofile` の結果を直接並べると、1 つのファイルの誤りで `lazy.lua` 全体が止まり、すべてのプラグインが読み込まれない。関数の `import` は、エラーを表示して残りを読み込む（lazy.nvim 11.17.5 で確認）。

## 衝突の検出

次の寄与は、Nix の評価で止める。

- 型に無い名前の項目
- 1 つの機能の中で、同じ名前の `data` が 2 つあるとき
- 2 つの機能が `editor` を決めたとき

同じプラグインの `opts` を 2 つの機能が足すことは正しい使い方なので、止めない（[spec のマージ](./spec-merge.md)）。同じキーを 2 つの機能が割り当てても、評価では分からない。Nix は Lua の中身を読まないため。

## 道具の持ち主

複数の機能が同じ道具を使うときは、それぞれの機能の `packages` に書く。PATH には一度だけ入り、片方の機能を外しても、もう一方が使う間は残る。

RustOwl のように、Neovim のためだけに別の flake から取る道具は、[neovim-tools.nix](../../../overlays/neovim-tools.nix) が pkgs に入れ、機能のコンポーネント（`nvim_rustowl.home.nix`）が指す。

## 採用しなかった案

- 道具の一覧にコメントで使い手を書く: 削除するときに人が対応を思い出す必要があり、消し忘れても何も起きない。
- spec を Neovim の設定ディレクトリ（`lua/features/`）に集める: 機能の追加と削除が 2 つのディレクトリに分かれ、機能を外した後の spec が残る。
- `lua/plugins/` の中に置いたまま機能の有無を判定する: 一括の import が無効な機能も読み込むので、読み込みを止められない。
- プラグイン本体も Nix から入れる: [プラグインの管理](./plugin-manager.md) を参照。
