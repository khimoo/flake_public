# NixOS で MUSA Studio を使う

[利用目的](../../hosts/purposes.dsl)で `make_music` を選ぶと、[起動コマンド](../../props/media/musa/default.nix)とアプリ一覧の **MUSA Studio** が入る。Quickshell Hub にトレイを統合するには `wine` も選ぶ。

## 初回インストール

1. [公式配布ページ](https://sigboost.audio/musa/ja/)から Windows x64 版をダウンロードする。
2. `musa --install /path/to/Setup.exe` を実行する。引数にはダウンロードしたファイルを指定する。
3. **Portable install in a folder** を選び、保存先を `C:\Musa` にする。
4. MUSA Studio にログインする。次回からは `musa` で起動する。

## AI エージェントから操作する

MUSA Studio にログインし、編集する作品を開く。T3 Code で「MUSA の選択中のクリップを確認して」と依頼する。

- `make_music` が [musa-mcp](../../props/media/musa/mcp.nix) を配布する。T3 Code の新しい環境では、環境の MCP サーバーに `musa` を一度登録する。コマンドは `~/.local/share/musa/mcp/bin/musa-mcp` の絶対パスで、引数は不要。Home Manager がリンク先を更新する。
- [ラッパー](../../props/media/musa/mcp.py) は公式 MCP のツールに加え、`musa_context` で現在の操作指針と Studio の状態、`musa_handoff` で引き継ぎ内容を取得できる。個人スキル `musa` は依頼ごとに最新の状態を確認するよう促す。MUSA の更新でツール一覧が変わったら新しいセッションを開く。
- `musa_run_script` は Wine から見えるファイルやプロセスを操作できる。作品の Undo で外部ファイルの変更は戻せない。ツールの一括自動承認は設定していない。

## 既存の環境を引き継ぐ

MUSA Studio をトレイから終了し、専用の Wine prefix をバックアップする。移行先が空いていることを確認し、prefix 全体を `${XDG_DATA_HOME:-$HOME/.local/share}/musa/prefix` に移す。アプリが `drive_c/Musa/musa-desktop/MUSA Studio.exe` にあれば、再インストールは不要。

## 起動できないとき

- prefix 直下の `musa.log` を確認する。日本語フォントの復旧は[Wine の手順](./japanese-fonts.md#確認と復旧)に従う。
- トレイが独立した小窓になる場合は `systemctl --user status wine-sni-bridge` を確認する。ブリッジの起動後に MUSA Studio を再起動する。

## 設計

Windows 版 1.0.0-beta.4 は CPU セットの照会とスレッドのスナップショットを必要とする。[専用 Wine](../../props/media/musa/wine.nix) は Wine Staging 11.21 の kernel32 から必要な呼び出しを[互換 DLL](../../props/media/musa/musacompat.c) に転送する。Wine の更新で [kernel32 の検査](../../props/media/musa/exports.py)が失敗したら、上流の実装とエクスポート表の配置を確認する。日本語フォントには共通の [wine-ja-run](../../props/gui/wine-ja.nix) を使う。

[トレイのブリッジ](../../props/gui/wine-sni-bridge/default.nix)は、Niri が XEmbed の親ウィンドウにフォーカスを移さないように親を非表示にする。Quickshell の右クリックメニューから **トレイメニューを表示** を選ぶと、Wine 側のメニューが開く。
