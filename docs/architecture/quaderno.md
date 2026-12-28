# Reading の共有範囲とバックアップ

使い方は [本棚・机・QUADERNO の同期と復元](../howtouse/quaderno.md) を参照。

[利用目的](../../hosts/purposes.dsl)で各ユーザーに `reading_desk` を選ぶと、[規則](../../props/notes/reading.dsl)と [Home Manager の設定](../../props/notes/reading.home.nix) が [Reading](https://github.com/khimoo/reading) と [Book Map](https://github.com/khimoo/book-map) を導入する。登録用の dptrp1 は [ローカルのパッケージ](../../props/notes/dpt-rp1-py/default.nix) を使う。

`reading_in_memex` は `memex` と `reading_desk` を合成し、Reading の置き場所を Vault の中の `~/sagyo/memex/Reading` にする。両 PC とも `pomu` にだけ明示して選ぶ。`reading_desk` だけを選んだ場合の置き場所は `~/Reading` のままで、`memex` だけを選んだ場合の Vault も変わらない。

両 PC は Google Drive の同じ restic リポジトリを使う。共有用の世代には PC 名と世代番号が付く。片方の PC が停止していても、もう片方が最後に送信を終えた資料を取得できる。資料 ID と変更履歴で版を照合し、統合できない変更は保留する。机のファイルには配置と資料への参照を記録する。

| 場所 | 用途 |
|---|---|
| `~/sagyo/memex/Reading/Library`、`Desks`、`QUADERNO` | 2台で共有する資料、机、端末に置く PDF |
| `~/sagyo/memex/Reading/Archive` | 保管済みの文書。2台では共有しない |
| `~/sagyo/memex/Reading/.quaderno` | 各 PC と端末の対応、前回の同期に使った PDF |
| `~/sagyo/memex/.Reading-share` | PC ごとの同期記録と転送用キャッシュ。`Reading` の隣に置く |
| `~/sagyo/memex/Knowledge/Reading` | 既存のリンクと読書メモ。資料の自動転送には使わない |

`Reading` と `.Reading-share` は Vault の中にあるが、Reading だけが同期とバックアップを受け持つ。`reading_in_memex` は2つを Vault の Git のローカル除外（`.git/info/exclude`）に加え、`memex backup` の対象からも外す。Git、git-annex、Reading が同じファイルを二重に扱わないようにするためである。

`reading_backup` を選んだ PC だけが毎日 `Reading` 全体を保存する。共有と通常の復元は別のタグを使う。保存先自体の消失や復旧鍵の紛失には対応できない。鍵は別の安全な場所にも保管する。

端末の更新は QUADERNO 上に一時フォルダを作って排他する。旧 PC-Exchange と SSH アーカイブの定期処理は起動しない。旧アーカイブの保管先は変更しない。
