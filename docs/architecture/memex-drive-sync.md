# memex の Google Drive 同期の設計

[reading_in_memex](../../props/notes/reading_in_memex.home.nix) が選ぶ memex-nix のモジュールが、Vault の `attachments/`、`Desks/`、`Library/` を [library-sync](https://github.com/khimoo/memex-nix/tree/main/packages/library-sync) に渡す。保存先は [利用目的の設定](../../hosts/purposes.dsl) に置く。机の文書とコードは Git で共有する。

- `attachments/` は Obsidian の添付。新規の貼り付け先は `attachments/`。
- `Desks/` は `Desks/.gitignore` の `*` に該当する未追跡ファイルのうち、指定拡張子だけを同期・バックアップする。`.Desks-sync/` は Git と memex backup から除外する。
- `Library/` は読書や執筆に使う資料。ノートは Vault 直下からのパスで資料を参照する。
- `.attachments-sync/` と `.Library-sync/` はその PC 専用の同期記録。各資料フォルダとともに Git と memex backup から除外する。

3つの restic リポジトリは復旧鍵を共有し、世代と同期記録を分ける。一つの復元で他の保存先を書き換えない。PC 間同期と日次バックアップの対象は [運用手順](../howtouse/memex-drive-sync.md) に記載する。

旧 git-annex の履歴と保存先は過去の版の復旧用に保持する。Git の古いコミットだけでは当時の添付の中身を取得できない。過去の版の確認には別の作業コピーを使う。
