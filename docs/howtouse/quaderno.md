# 本棚・机・QUADERNO の同期と復元

[利用目的](../../hosts/purposes.dsl) の `reading_in_memex` を選択した PC で使います。[共有範囲とバックアップ](../architecture/quaderno.md) に保存場所をまとめています。

この文書の `Reading/` は `~/sagyo/memex/Reading/` を指します。`reading_desk` だけを選択した場合は `~/Reading/` と読み替えてください。

## 普段の使い方

1. PDF を `Reading/Library/` に保存します。Reading が資料ごとのフォルダを作ります。翻訳や図は同じフォルダに置きます。
2. Book Map を開き、＋ またはドラッグで資料を並べます。机は `Reading/Desks/` に保存されます。
3. 手書きしたい PDF は `Reading/QUADERNO/` にコピーします。端末の文書を閉じ、同じ LAN に接続します。

自動同期を待たずに反映するには `reading sync`、PC 間だけなら `reading share` を使います。Bluetooth PAN で接続するときは本体と PC をペアリングし、`reading sync --bluetooth` を実行します。

`reading status` で保留件数を確認できます。詳細は `journalctl --user -u reading.service` で確認します。端末に `Reading.sync.lock` が残った場合は両 PC の同期を停止し、空のフォルダであることを確認してから取り除きます。

## `~/Reading` から Vault の中へ移すとき

両 PC の移動が終わるまで、どちらの同期も再開しません。

1. 両 PC で Book Map と Obsidian を閉じ、`systemctl --user stop reading.service` で同期を止めます。バックアップ担当では `reading-backup.timer` も止め、実行中の `reading-backup.service` があれば終了を待ちます。
2. 各 PC で、Vault の Git が両ディレクトリを追跡していないことを確認します。移動前にローカル除外を設定し、その PC の `Reading` と `.Reading-share` を一組で移し、旧パスに互換リンクを置きます。同期記録は PC ごとに異なるため、もう1台の `.Reading-share` や `Reading/.quaderno` を流用しないでください。移動先に同名のフォルダがある場合は、中身を確認して別名で退避してから実行します。

   ```sh
   cd ~/sagyo/memex
   test -z "$(git ls-files -- Reading .Reading-share)" &&
     printf '\n/Reading/\n/.Reading-share/\n' >> .git/info/exclude &&
     git check-ignore -q Reading/ && git check-ignore -q .Reading-share/ &&
     mv -nT ~/Reading ~/sagyo/memex/Reading &&
     mv -nT ~/.Reading-share ~/sagyo/memex/.Reading-share &&
     ln -sT ~/sagyo/memex/Reading ~/Reading &&
     ln -sT ~/sagyo/memex/.Reading-share ~/.Reading-share
   ```

3. 両 PC で `reading_in_memex` を選択した[環境を適用](../../README.md#セットアップ適用)し、ログインし直します。適用すると同期が始まることがあるため、両 PC の手順 2 が終わってから行います。
4. `git -C ~/sagyo/memex check-ignore Reading/ .Reading-share/` が2行とも表示することを確認してから、Obsidian を開きます。
5. 1台ずつ `reading share` を実行し、`reading status` で保留がないことを確認します。`reading.service` と、バックアップ担当の `reading-backup.timer` が動いていなければ開始します。

`~/sagyo/memex/Knowledge/Reading` は移行の対象外です。

## 新しい PC と交換するとき

同じ識別名を使う PC は同時に起動しません。旧 PC が使える場合は先に `reading share` を完了させ、両側で Book Map を閉じます。移行中は端末を切断してください。

1. 新しい PC に同じ利用目的と識別名を設定します。共有は2台までです。日次バックアップの担当だけに `reading_backup` を選びます。
2. Vault を clone してから[環境を適用](../../README.md#セットアップ適用)し、ログインし直してから `systemctl --user stop reading.service` で自動同期を止めます。バックアップ担当では `reading-backup.timer` も止めます。
3. 適用後に Vault を clone した場合は、同期再開前に `memex apply-excludes` を実行します。rclone の `gdrive` を同じ Drive に接続します。既存の復旧鍵を `~/.config/reading/backup.key` に権限 600 で配置します。既存の保存先で `backup-init` は実行しません。
4. 旧 PC が使える場合は同期を止め、`~/sagyo/memex/` の `Reading` と `.Reading-share` を一組で、新しい PC の同じ場所へ移します。別の識別名の PC から同期記録を流用しないでください。自動作成されたフォルダがあれば別名で退避してから移します。
5. 旧 PC が失われた場合は `reading recover-share --target ~/Reading-rescue` で、その PC が最後に送った版を未使用の場所へ復元します。復元先の `Reading` と `.Reading-share` を確認します。`~/sagyo/memex/` に同名のフォルダがあれば退避し、復元した2つを一緒に移します。端末との対応は同期時に作り直すため、通常のバックアップから `.quaderno` を移さないでください。自分の送信履歴がない新規 PC は空の本棚から開始できます。
6. 新しい PC、もう1台の順に `reading share` を実行します。保留や競合を解消し、両方の資料と机が一致することを確認します。端末の Wi-Fi を有効にして `dptrp1 --addr 端末のIPアドレス register` で登録し、端末の PIN を入力します。鍵や PIN は Git に入れません。
7. `systemctl --user start reading.service` で同期を再開し、バックアップ担当ではタイマーも再開します。

## 過去の資料を取り戻す

`reading snapshots` で一覧を確認し、`reading restore --snapshot 世代ID --target ~/Reading-recovered` で通常のバックアップを復元します。復元先は未使用のパスにします。復元先で同期を開始せず、必要な資料を確認して取り出してください。共有対象外の Archive もこちらから取り出せます。

旧 `~/Quaderno/Send` への投入は不要です。過去の受信資料や保管済みの文書は自動では削除しません。
