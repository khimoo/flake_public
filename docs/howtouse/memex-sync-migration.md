# memex の3つの保存先を一つにまとめる

設計: [memex の Google Drive 同期の設計](../architecture/memex-drive-sync.md)

`Library-v1`、`Attachments-v1`、`Desks-v1` から `Memex-v1` へ移ります。新しい保存先と同期記録は空から始めます。以前の保存先と同期記録は変更しません。デスクトップを先に、spin713 を後に切り替えます。

## 切り替える前

1. 両 PC で `library-sync status`、`attachments-sync status`、`desks-sync status` を実行し、保留中のパスを控えます。解消できるものは解消します。残したものは、切り替え後の初回同期で差として表示されます。
2. 両 PC で Vault の Git を push、pull して揃えます。
3. 両 PC で以前の同期を止めます。実行中の同期が終わるまで待ちます。

   ```sh
   systemctl --user stop {library,attachments,desks}-sync.timer
   systemctl --user is-active {library,attachments,desks}-sync.service   # すべて inactive になるまで待つ
   ```

4. デスクトップではバックアップも止めます。

   ```sh
   systemctl --user stop {library,attachments,desks}-backup.timer
   ```

5. デスクトップで新しい保存先を作ります。

   ```sh
   LIBRARY_ROOT="$HOME/sagyo/memex" LIBRARY_REPOSITORY=rclone:gdrive:Memex-v1 \
     LIBRARY_PASSWORD_FILE="$HOME/.config/reading/backup.key" library-sync backup-init
   ```

## 切り替える

切り替え前から開いている端末の `library-sync` は、以前の保存先を使います。**ログインし直すまでは `library-sync` を直接実行せず、`systemctl` で起動してください。**

1. デスクトップに新しい世代を適用し、同期とバックアップを実行します。

   ```sh
   systemctl --user start library-sync.service
   systemctl --user start library-backup.service
   journalctl --user -u library-sync.service -u library-backup.service -n 30
   ```

2. デスクトップの同期が成功してから、spin713 に新しい世代を適用し、同期を実行します。

   ```sh
   systemctl --user start library-sync.service
   journalctl --user -u library-sync.service -n 100
   ```

3. 両 PC の資料に差があれば、spin713 の同期は何も変更せずに停止し、差のあるパスを表示します。ログインし直し、[差の確認](https://github.com/khimoo/memex-nix/tree/main/packages/library-sync#両方の-pc-に資料がある場合)に従って残す資料を決めます。不要な資料を削除してから、spin713 で `library-sync sync --confirm-merge` を実行します。
4. 両 PC でログインし直し、`library-sync status` の保留が 0 件であることと、`systemctl --user list-timers` に `library-sync.timer` があることを確認します。`library-backup.timer` はデスクトップにだけあります。`attachments-*` と `desks-*` のタイマーは残りません。

## 以前の世代を取り出す

以前の保存先を指定して `library-sync` を実行します。`LIBRARY_ROOT` には存在しないフォルダを指定します。以前の同期記録を変更せず、誤って `sync` を実行しても資料フォルダがないため停止します。

```sh
(
  unset LIBRARY_FOLDERS LIBRARY_INCLUDE LIBRARY_EXCLUDE LIBRARY_FILE_FILTER
  export LIBRARY_ROOT="$HOME/memex-old/attachments"
  export LIBRARY_REPOSITORY=rclone:gdrive:Attachments-v1   # または Library-v1、Desks-v1
  export LIBRARY_PASSWORD_FILE="$HOME/.config/reading/backup.key"
  library-sync snapshots                                   # 日次バックアップの世代
  library-sync restore --snapshot 世代ID --target ~/attachments-recovered
  library-sync log 図.png                                  # PC 間同期の世代
  library-sync restore-file 図.png --snapshot 世代ID --target ~/図.png
)
```

以前の保存先のパスにはフォルダ名が付きません。`attachments/図.png` は `図.png` と指定します。

## 以前の構成に戻す

1. 両 PC で `library-sync sync` を実行し、保留がないことを確認します。
2. 両 PC で `library-sync.timer` を、デスクトップで `library-backup.timer` も止めます。
3. 両 PC に以前の世代を適用します。

以前の同期は、切り替え後に両 PC で同じになった変更をそのまま受け入れます。片方が保留した場合は、もう片方で同期してからやり直してください。`Memex-v1` と `.memex-sync/` は残ります。再び切り替えるときは、残っている `.memex-sync/` と保存先をそのまま使います。
