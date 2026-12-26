# Telescope と Oil

Telescope でファイル・文字列・シンボルのファジー検索を行い、Oil でディレクトリを通常のバッファのように編集します。

設定ファイル: [nvim_telescope.lua](../../../props/editor/neovim/nvim_telescope.lua)、`lua/plugins/oil.lua`

## 検索（Telescope）

| キー | 機能 | 説明 |
|------|------|------|
| `<leader>ff` | find_files | ファイル名で検索。2〜3 文字の入力で素早く絞り込める |
| `<leader>fg` | live_grep | カレントディレクトリ配下を ripgrep で全文検索する |
| `<leader>fb` | buffers | 開いているバッファを選択して切り替える |
| `<leader>fo` | oldfiles | 最近開いたファイルの履歴から選択する |
| `<leader>fs` | lsp_document_symbols | 現在のファイル内の関数・型・変数の一覧を表示する |
| `<leader>fS` | lsp_workspace_symbols | ワークスペース全体からシンボルを検索する |
| `<leader>fh` | help_tags | Neovim のヘルプタグを検索する |
| `<leader>ft` | `:Telescope` | Telescope のコマンド一覧を表示する |

`find_files` と `live_grep` は、Neovim のカレントディレクトリ配下を対象に検索します。そのため、プロジェクトのルートディレクトリで Neovim を起動するか、`:cd` で移動してから利用してください。
なお、診断や参照の一覧確認には [trouble.nvim](./trouble.md) を使用します（`<leader>xx`、`<leader>xr`）。

Telescope のウィンドウ内では、以下のキーで操作します。

| キー | 動作 |
|------|------|
| `<C-n>` / `<C-p>` | 候補を次 / 前へ移動 |
| `<CR>` | 選択した項目を開く |
| `<C-x>` | 水平分割で開く |
| `<C-v>` | 垂直分割で開く |
| `<C-t>` | 検索結果を trouble に送る |

## ディレクトリの編集（Oil）

`<leader>fe` を押すと、現在開いているファイルのディレクトリが Oil のバッファとして開きます。通常のテキストと同様に行を編集して保存（`:w`）するだけで、ファイルの作成、名前の変更、削除が反映されます。

キーは Oil のデフォルトのままです。Oil のバッファ内で `g?` を押すと一覧を確認できます。
