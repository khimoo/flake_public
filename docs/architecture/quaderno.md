# Reading の共有範囲とバックアップ

使い方は [本棚・机・QUADERNO の同期と復元](../howtouse/quaderno.md) を参照。

[利用目的](../../hosts/purposes.dsl)で各ユーザーに `reading_desk` を選ぶと、[規則](../../props/notes/reading.dsl)と [Home Manager の設定](../../props/notes/reading.home.nix) が [Reading](https://github.com/khimoo/reading) と [Book Map](https://github.com/khimoo/book-map) を導入する。登録用の dptrp1 は [ローカルのパッケージ](../../props/notes/dpt-rp1-py/default.nix) を使う。

両 PC は Google Drive の同じ restic リポジトリを使う。共有用の世代には PC 名と世代番号が付く。片方の PC が停止していても、もう片方が最後に送信を終えた資料を取得できる。資料 ID と変更履歴で版を照合し、統合できない変更は保留する。机のファイルには配置と資料への参照を記録する。

| 場所 | 用途 |
|---|---|
| `~/Reading/Library`、`Desks`、`QUADERNO` | 2台で共有する資料、机、端末に置く PDF |
| `~/Reading/.quaderno` | 各 PC と端末の対応、前回の同期に使った PDF |
| `~/.Reading-share` | PC ごとの同期記録と転送用キャッシュ |
| `~/sagyo/memex/Knowledge/Reading` | 既存のリンクと読書メモ。資料の自動転送には使わない |

`reading_backup` を選んだ PC だけが毎日 `~/Reading` 全体を保存する。共有と通常の復元は別のタグを使う。保存先自体の消失や復旧鍵の紛失には対応できない。鍵は別の安全な場所にも保管する。

端末の更新は QUADERNO 上に一時フォルダを作って排他する。旧 PC-Exchange と SSH アーカイブの定期処理は起動しない。旧アーカイブの保管先は変更しない。
