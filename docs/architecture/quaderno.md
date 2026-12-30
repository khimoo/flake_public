# 本棚・机・QUADERNO の共有範囲

[利用目的](../../hosts/purposes.dsl)で選ぶ [reading_desk](../../props/notes/reading.dsl) が [Library の PC 間同期](https://github.com/khimoo/memex-nix/tree/main/packages/library-sync)、[QUADERNO との同期](https://github.com/khimoo/memex-nix/tree/main/packages/quaderno-sync)、[Book Map](https://github.com/khimoo/memex-nix/tree/main/packages/book-map) を導入する。[単独での設定](../../props/notes/reading.home.nix)では本棚と机の親ディレクトリを `~/Reading` にする。

両 PC の利用者は [reading_in_memex](../../props/notes/reading_in_memex.home.nix) を選択する。Vault 内のパス、同期対象、除外規則、ツール間の連携は [memex-nix](https://github.com/khimoo/memex-nix) の `reading-desk` と `reading-in-memex` モジュールが決める。このリポジトリは保存先、PC 名、鍵の場所、通知、GPU の割り当てを渡す。以下は Vault 直下からの相対パス。

| 場所 | 管理方法 |
|---|---|
| `attachments/` と `.attachments-sync/` | [添付の同期と復元](../howtouse/memex-drive-sync.md) |
| `Library/` | 通常ファイルを library-sync で PC 間共有。reading_backup を選んだ PC が毎日バックアップする |
| `.Library-sync/` | 各 PC の同期記録とキャッシュ。別の PC にコピーしない |
| `QUADERNO/` | 各 PC と端末の間で PDF の配置と手書きを同期。リンク先の資料は Library に残せる |
| `Desks/` | 文書と配置は Git、指定された画像などは desks-sync で共有する |
| `Knowledge/ノート/` | 既存のリンクと読書メモ |
| `Reading/` と `.Reading-share/` | 移行前のデータと同期記録。新しい同期では参照しない |

`attachments`、`.attachments-sync`、`Library`、`.Library-sync`、`QUADERNO` と旧データの 2 フォルダは Vault の Git と memex backup から除外する。QUADERNO だけにあるノートを PC 間共有や日次バックアップに含めるには、[手順](../howtouse/quaderno.md)に沿って原本を Library に置く。

PC 間の同期と日次バックアップは同じ restic リポジトリに別タグで保存する。旧 Reading のリポジトリは復旧用に残す。復旧鍵と保存先を同時に失うと復元できない。
