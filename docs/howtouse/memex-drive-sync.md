# memex の Google Drive 同期

Obsidian で貼り付けた画像は `attachments/` に保存します。読書資料は `Library/` に置きます。ノートと机の配置は Git で共有します。[保存先の設計](../architecture/memex-drive-sync.md)と[本棚の使い方](./quaderno.md)も参照してください。

## 同期と復元

- 両 PC で約 5 分ごとに同期します。すぐに反映するには送信側、受信側の順に `attachments-sync sync` を実行します。隠しファイルとリンクは共有しません。
- `attachments-sync status` で保留件数を確認し、`journalctl --user -u attachments-sync.service` で詳細を確認します。削除や改名は旧パスの削除が保留されるので、両 PC の内容を見比べて揃えます。
- デスクトップは毎日、隠しファイルも含めてバックアップします。`attachments-sync snapshots` で世代を選び、`attachments-sync restore --snapshot 世代ID --target ~/attachments-recovered` で新しい場所に復元します。必要なファイルだけを元の場所に戻します。

## 机のファイル

`Desks/.gitignore` の許可リストにある文書・コード・配置は Git で管理します。
`*` で無視した PDF、PNG、JPEG、WebP、GIF、SVG、MP4、CSV は `desks-sync` で共有します。
他の未追跡ファイルは自動で保護されません。個別に無視したファイルやビルド先は同期しません。
`desks-sync status` で確認できます。管理方法を変えるときは両 PC で `desks-sync.timer` と
`desks-sync.service` を止め、両方の Git とファイルを揃えてからタイマーを再開します。

## 新しい PC

Vault を用意し、[利用目的](../../hosts/purposes.dsl)で `reading_in_memex` を選びます。rclone の接続名は `gdrive` です。既存の鍵を `~/.config/reading/backup.key` に権限 600 で配置します。既存のリポジトリで `backup-init` は実行しません。

未使用の PC 名では空の `attachments/` に同期できます。以前の PC 名を引き継ぐ場合は旧 PC の同期を止め、`attachments-sync recover --target ~/attachments-rescue` で最後に送信した世代の資料と同期記録を取得します。

### rclone の共有 OAuth クライアントから移行する場合

rclone の共有 OAuth クライアントは 2026 年中に廃止予定のため、個人の client_id と client_secret を取得して使用してください（詳細は [rclone 公式手順](https://rclone.org/drive/#making-your-own-client-id) を参照）。
共有クライアントで作成した既存ファイルは、新しいクライアントで `scope` を `drive.file` に設定した場合、見えなくなることがあります。そのため、移行後の新しいクライアントでは `scope` を `drive`（Drive 全体の読み書き・削除権限）に指定して認可を行ってください。
OAuth 同意画面の設定が「Testing」のままだと認可の有効期限が 7 日間で切れてしまうため、継続利用する場合は公開ステータス（In production）になっているか確認してください。
