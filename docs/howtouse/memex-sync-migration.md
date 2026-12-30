# 旧バックアップから資料を取り出す

現在の資料は [Memex-v1 の復元手順](./memex-drive-sync.md)で戻します。統合前の版が必要なときだけ Google Drive の `Memex-Archive/` を使います。旧設定は Drive 直下を参照するため、そのまま再開しないでください。

| Memex-Archive 内の保存先 | 内容 |
|---|---|
| `Library-v1/`、`Attachments-v1/` | 本棚と添付の同期・バックアップ世代 |
| `Desks-v1/` | 統合前の机の保存先。退避時点で保存世代はありません |
| `Reading-v1/` | 旧 Reading の同期・バックアップ世代 |
| `Legacy-Reading-20261229/desktop/`、`Legacy-Reading-20261229/spin713/` | 各 PC の旧 Reading、同期記録、Git の退避データ |
| `memex-annex/` | 旧 git-annex のファイル本体。履歴の確認には当時の Git 作業コピーを別に用意します |
| `Sessions-20261231/` | 廃止した AI セッションの記録。Markdown のまま置いています |

## 以前の世代を取り出す

`memex-annex/` と `Sessions-20261231/` 以外は restic で開けます。以下は本棚の例です。`repo` を表の保存先に合わせ、世代と収録パスを確認します。rclone は [両 PC の設定](./memex-drive-sync.md#新しい-pc)を使います。

```sh
repo=Library-v1
archive_restic() {
  nix shell nixpkgs#restic -c restic --no-lock \
    -r "rclone:gdrive:Memex-Archive/$repo" \
    -p "$HOME/.config/reading/backup.key" "$@"
}
archive_restic snapshots
```

同じシェルで `世代ID` を選んだ ID に置き換えます。復元先は Vault の外に新しく作ります。

```sh
archive_restic ls 世代ID
target=$(mktemp -d "$HOME/memex-recovered.XXXXXXXX")
archive_restic restore 世代ID --target "$target"
printf '%s\n' "$target"
```

中身を確認し、必要な資料だけを取り出します。古い同期記録や `.git/` を現役の Vault に上書きしないでください。
