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

## 黒本練習モードで曲の調とスケールを見る

黒本練習モードは、MUSA Studio に入れた自作の拡張 `user.music.kurohon`。MUSA Studio の **黒本** の画面で曲を選ぶと、調が変わるところで曲を区切り、コードごとのスケールと、区間に共通する音を表示する。

- 曲を足すときは、譜面の写真を付けて「黒本練習モードに追加して」と依頼する。個人スキル `kurohon` が、写真の書き写しから分析までの手順を持つ。
- 区間の調と定型の名前（Extended Cadence など）は、Impro-Visor の分析が出す。分析していない曲は、譜面の段で区切って表示する。
- 違って聞こえるところは、自分の解釈で上書きする。
  1. 五線譜の上を、始めのコードから終わりのコードまでドラッグする。一つのコードだけなら、そのコードの中で横に動かす。見えている範囲より長いときは、始めのコードを押し、終わりのコードを Shift を押しながら押す。
  2. 五線譜の上に出た調の名前から、その範囲の調を選ぶ。スケールは調に合わせて変わる。
  3. 一つのコードだけ別のスケールにするときは、右側のコード名の下のスケール名から選ぶ。
- 上書きした範囲の目の印を押すと、その範囲だけ Impro-Visor の分析に戻る。もう一度押すか、曲を開き直すと、自分の解釈に戻る。調の名前を押すと、調を選び直すか、**✕** で上書きを消せる。
- 上書きは、繰り返しで同じ小節を弾くところすべてに効く。クリシェの動く音は画面から書けないので、エージェントに依頼する。
- 分析だけを手元で見るときは `improvisor-roadmap 曲.musicxml` を実行する。結果は JSON で標準出力に出る。

## 既存の環境を引き継ぐ

MUSA Studio をトレイから終了し、専用の Wine prefix をバックアップする。移行先が空いていることを確認し、prefix 全体を `${XDG_DATA_HOME:-$HOME/.local/share}/musa/prefix` に移す。アプリが `drive_c/Musa/musa-desktop/MUSA Studio.exe` にあれば、再インストールは不要。

## 起動できないとき

- prefix 直下の `musa.log` を確認する。日本語フォントの復旧は[Wine の手順](./japanese-fonts.md#確認と復旧)に従う。
- トレイが独立した小窓になる場合は `systemctl --user status wine-sni-bridge` を確認する。ブリッジの起動後に MUSA Studio を再起動する。

## 設計

Windows 版 1.0.0-beta.4 は CPU セットの照会とスレッドのスナップショットを必要とする。[専用 Wine](../../props/media/musa/wine.nix) は Wine Staging 11.21 の kernel32 から必要な呼び出しを[互換 DLL](../../props/media/musa/musacompat.c) に転送する。Wine の更新で [kernel32 の検査](../../props/media/musa/exports.py)が失敗したら、上流の実装とエクスポート表の配置を確認する。日本語フォントには共通の [wine-ja-run](../../props/gui/wine-ja.nix) を使う。

[トレイのブリッジ](../../props/gui/wine-sni-bridge/default.nix)は、Niri が XEmbed の親ウィンドウにフォーカスを移さないように親を非表示にする。Quickshell の右クリックメニューから **トレイメニューを表示** を選ぶと、Wine 側のメニューが開く。

黒本練習モードの分析には [Impro-Visor](https://github.com/Impro-Visor/Impro-Visor) の roadmap 分析を使う。ジャズの定型の辞書と構文解析から、調の区間を決める。自作の規則は、曲を足すたびに例外への対処が増えるので使わない。[improvisor-roadmap](../../props/media/musa/improvisor/default.nix) は、分析の部分だけを画面なしで動かす。

- 分析と自分の解釈は、曲ごとに別のファイルに保存する。分析をやり直しても解釈は残り、解釈を書いても分析は変わらない。解釈は、書いた範囲だけを分析から置き換えて表示する。
- 画面で選べるスケールは、Impro-Visor の辞書がそのコードに挙げるもののうち、よく使うもの。
- Impro-Visor の辞書は変更しない。聞こえ方の違いは解釈として記録する。
- Impro-Visor のライセンスは GPL-2.0。拡張は出力の JSON を読むだけで、Impro-Visor のコードと辞書を含まない。
- JDK は、同じ `make_music` の環境にある JJazzLab と同じ版を使う。
