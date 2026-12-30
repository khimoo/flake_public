# memex の Google Drive 同期の設計

[reading_in_memex](../../props/notes/reading_in_memex.home.nix) が選ぶ memex-nix のモジュールが、Vault の `Library/`、`Desks/`、`attachments/` を一つの [library-sync](https://github.com/khimoo/memex-nix/tree/main/packages/library-sync) に渡す。保存先は [利用目的の設定](../../hosts/purposes.dsl) に置く。机の文書とコードは Git で共有する。

- 3つのフォルダは一つの restic リポジトリ、一つの世代、一つの同期記録で扱う。フォルダの間で資料を移しても、相手の PC と復元先に移動の途中の状態が現れない。
- 引き換えに、一つのフォルダの問題で全体の同期が止まる。大量の削除の判定だけはフォルダごとに行い、小さいフォルダの消失を見逃さない。
- `Library/` と `attachments/` は、Git が追跡していない通常のファイルをすべて扱う。`Desks/` は `Desks/.gitignore` の `*` に該当するファイルのうち、指定した拡張子だけを扱う。
- バックアップの対象は同期と同じにする。隠しファイルとリンクは含まない。
- 同期記録は Vault の隣の `.memex-sync/` に置く。Vault の外なので、Git と memex backup の除外規則は要らない。別の PC にコピーしない。

現在の保存先は `Memex-v1`。統合前の世代と旧 git-annex の実体は [Memex-Archive](../howtouse/memex-sync-migration.md) に残す。古い Git コミットだけでは当時の添付を復元できない。Vault に残る旧同期記録は Git と memex backup から引き続き除外する。
