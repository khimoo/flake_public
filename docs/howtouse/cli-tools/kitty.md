# kitty

設定ファイルは [kitty.conf](../../../props/gui/kitty.conf) です。リポジトリ内のファイルへのシンボリックリンクになっているため、ファイルを編集すれば `switch` を実行しなくても変更が反映されます。
kitty 上で `Ctrl+Shift+F5` を押すと設定が再読み込みされます。ただし、`dynamic_background_opacity`・`allow_remote_control`・`listen_on` の変更は、kitty を再起動するまで反映されません。`shell_integration` の変更は、再読み込みの後に開いたウィンドウから反映されます。
会社 PC（nixos-work-wsl）でも、WSLg 上で同じ設定の kitty が動作します（詳細は [wsl.md](../wsl.md#kitty-と-gui-アプリ) を参照）。

設計: [kitty の設計](../../architecture/kitty.md) / [ウィンドウとキーの役割分担](../../architecture/window-model.md)

## キー操作

端末を増やすときは `Ctrl+Shift+N` を押します。今のディレクトリで新しいウィンドウが開き、配置と移動は [Niri](../niri.md) で行います。

このほかは kitty の既定のキーです。よく使うものは次のとおりです。

| キー | 動作 |
|------|------|
| `Ctrl+Shift+C` / `Ctrl+Shift+V` | コピー / 貼り付け |
| `Ctrl+Shift+H` | スクロールバックを開く |
| `Ctrl+Shift+G` | 直前のコマンドの出力を開く |
| `Ctrl+Shift+右クリック` | クリックした位置のコマンドの出力を開く |
| `Ctrl+Shift+=` / `Ctrl+Shift+-` / `Ctrl+Shift+Backspace` | 文字を大きくする / 小さくする / 元に戻す |
| `Ctrl+Shift+A` に続けて `M` / `L` / `D` | 不透明度を上げる / 下げる / 設定値に戻す |
| `Ctrl+Shift+F11` | 全画面表示 |
| `Ctrl+Shift+F5` | 設定を再読み込みする |

タブと分割も既定のキー（`Ctrl+Shift+T`、`Ctrl+Shift+Enter` など）で使えます。Niri の無い会社 PC で端末を並べたいときに使ってください。すべてのキーは [kitty の公式ドキュメント](https://sw.kovidgoyal.net/kitty/overview/) で確認できます。

Niri での全画面透過の見た目は未確認です。固定版には `fullscreen-backdrop-color` がないため、その設定を追加すると読み込みエラーになります。確認手順は [Niri](../niri.md) を参照してください。

## スクロールバック

スクロールバックとコマンドの出力は、[kitty-scrollback.nvim](https://github.com/mikesmithgh/kitty-scrollback.nvim) が Neovim で開きます。`/` で検索し、`v` で選択します。

| キー | 動作 |
|------|------|
| `<leader>y` | 選択した文字列をクリップボードにコピーして閉じる |
| `y` | クリップボードにコピーし、貼り付けウィンドウを開く |
| `q` | 閉じる |

貼り付けウィンドウでは、コピーした文字列を編集してからシェルに送れます。

| キー | 動作 |
|------|------|
| `Ctrl+Enter` | シェルに送って実行する |
| `Shift+Enter` | シェルに貼り付ける（実行しない） |
| `g?` | キーの案内を表示する / 隠す |
| `q` | 貼り付けウィンドウだけを閉じる |

この設定が入る前に起動した kitty では、設定を再読み込みするとスクロールバックを開けなくなります。kitty を起動し直してください。

## 他の端末機能の代わりの実現方法

- **vi 風コピーモード**: 組み込み機能はありません。スクロールバックを Neovim で開いて代用します。
- **画面上のパス、URL、単語をラベルで選択**: `kitten hints` を使用します（デフォルトは `Ctrl+Shift+P` 系）。
- **カラーテーマのプレビューと選択**: `kitten themes` を使用します。
- **コマンドパレット**: 存在しません。
