# 本棚・机・QUADERNO の同期と復元

[利用目的](../../hosts/purposes.dsl) で `reading_in_memex` を選択した PC で使います。以下のパスは [Vault 直下](../architecture/quaderno.md) からの相対パスです。切り替え後はログインし直してください。

## 普段の使い方

1. 本や訳文を `Library/` に保存します。フォルダ分けは自由です。PC 間の同期は約 5 分ごとです。すぐに反映するには送信側、受信側の順に `library-sync sync` を実行します。
2. Book Map の＋ボタンやドラッグで資料を机に置きます。配置は `Desks/` に保存されます。
3. 持ち出す PDF のシンボリックリンクを `QUADERNO/` に作ります。たとえば Vault 直下で `ln -sr Library/本.pdf QUADERNO/本.pdf` を実行します。端末側でリンクに対応する PDF を改名しても、原本名は変わりません。
4. PC と端末で文書を閉じ、同じ LAN で `quaderno-sync sync` を実行します。ペアリング済みの Bluetooth を使う場合は `--bluetooth` を付けます。端末で開いている文書を判別できないため、端末との同期は手動です。

端末で作ったノートは `QUADERNO/` に通常の PDF として届きます。日次バックアップに含めるには、端末との同期後に PDF を Library に移し、元の場所にリンクを作ります。内容を変更せずにもう一度 `quaderno-sync sync` を実行し、対応を確定します。

## 状態確認と復元

- `library-sync status` と `journalctl --user -u library-sync.service` で保留を確認します。改名した場合も旧パスの削除は保留されます。内容を確認して両 PC のファイルを揃えます。
- `quaderno-sync status` は端末の PDF 件数を表示します。リンクを外した後に `quaderno-sync sync --allow-removals` を実行すると、未変更の削除候補すべてを端末から削除します。端末に `Reading.sync.lock` が残ったら、両 PC の同期が停止し、フォルダが空であることを確認して取り除きます。
- 新しい PC では rclone の接続、復旧鍵 `~/.config/reading/backup.key`（権限 600）、端末登録を準備します。既存の保存先に `backup-init` を実行しないでください。同じ PC 名を再利用する場合は旧 PC の同期を止め、`library-sync recover --target ~/Library-rescue` で最後に送信した世代と同期記録を復元できます。
- `library-sync snapshots` で日次バックアップを確認し、`library-sync restore --snapshot 世代ID --target ~/Library-recovered` で未使用の場所へ復元します。
