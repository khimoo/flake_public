# memex の Google Drive 同期

Vault の `Library/`、`Desks/`、`attachments/` を、Google Drive の `Memex-v1` にまとめて同期・バックアップします。Obsidian で貼り付けた画像は `attachments/` に、読書資料は `Library/` に置きます。ノートと机の配置は Git で共有します。[保存先の設計](../architecture/memex-drive-sync.md)、[本棚の使い方](./quaderno.md)、[旧バックアップからの復元](./memex-sync-migration.md)も参照してください。

## 同期と復元

パスは `attachments/図.png` のように Vault から指定します。

- 両 PC で約 5 分ごとに同期します。すぐに反映するには送信側、受信側の順に `library-sync sync` を実行します。隠しファイルとリンクは対象外です。
- 3つのフォルダの間の移動は、一度の同期で相手に伝わります。
- `library-sync status` で保留したパスを、`journalctl --user -u library-sync.service` で詳細を確認します。削除の扱いと保留の解消は [library-sync の説明](https://github.com/khimoo/memex-nix/tree/main/packages/library-sync)に従います。
- 1 ファイルだけ戻すときは、`library-sync log パス` で世代を調べ、`library-sync restore-file パス --snapshot 世代ID` で取り出します。
- デスクトップは同じ対象を毎日バックアップします。`library-sync snapshots` で世代を選び、`library-sync restore --snapshot 世代ID --target ~/memex-recovered` で新しい場所に復元します。必要なファイルだけを元の場所に戻します。

3つのフォルダのどれかがないときや、Vault の Git で判定できないときは、同期とバックアップの全体が停止します。フォルダと `Desks/.gitignore` を戻してください。

## 机のファイル

`Desks/.gitignore` の許可リストにある文書・コード・配置は Git で管理します。
`*` で無視した PDF、PNG、JPEG、WebP、GIF、SVG、MP4、CSV は `library-sync` で共有します。
他の未追跡ファイルは自動で保護されません。個別に無視したファイルやビルド先は同期しません。
管理方法を変えるときは両 PC で `library-sync.timer` と `library-sync.service` を止め、
両方の Git とファイルを揃えてからタイマーを再開します。

## 新しい PC

Vault を用意し、[利用目的](../../hosts/purposes.dsl)で `reading_in_memex` を選びます。rclone の接続名は `gdrive` です。既存の鍵を `~/.config/reading/backup.key` に権限 600 で配置します。既存のリポジトリで `backup-init` は実行しません。

未使用の PC 名では、Vault に空の `Library/` と `attachments/` を作ると同期できます。以前の PC 名を引き継ぐ場合は旧 PC の同期を止め、`library-sync recover --target ~/memex-rescue` で最後に送信した世代を取得します。`~/memex-rescue/memex/` に3つのフォルダの資料が、`~/memex-rescue/.memex-sync/` に同期記録が入ります。資料を Vault に、同期記録を Vault の隣に移してから同期します。

### rclone の共有 OAuth クライアントから移行する場合

rclone の共有 OAuth クライアントは 2026 年中に廃止予定のため、個人の client_id と client_secret を取得して使用してください（詳細は [rclone 公式手順](https://rclone.org/drive/#making-your-own-client-id) を参照）。
共有クライアントで作成した既存ファイルは、新しいクライアントで `scope` を `drive.file` に設定した場合、見えなくなることがあります。そのため、移行後の新しいクライアントでは `scope` を `drive`（Drive 全体の読み書き・削除権限）に指定して認可を行ってください。
OAuth 同意画面の設定が「Testing」のままだと認可の有効期限が 7 日間で切れてしまうため、継続利用する場合は公開ステータス（In production）になっているか確認してください。
