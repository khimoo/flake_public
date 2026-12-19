# Vault の骨格の設計

使い方は [Vault の骨格を編集する](../howtouse/memex-vault-skeleton.md) を参照してください。

静的な骨格の正本は memex-nix の `skeleton/` にあります。Vault のノートと Obsidian の設定は、Vault 側で管理します。資料の中身は [Drive 同期](memex-drive-sync.md) が扱います。

[memex.home.nix](../../props/notes/memex.home.nix) は `skeletonLinkSource` に Dev モードの固定パスを渡します。Vault 内のリンクはファイル単位なので、同じディレクトリ内にノートとテンプレートを置けます。Dev モードは固定パスのリンク先を切り替えます。OFF では flake が固定した `vault-skeleton` パッケージ、ON では利用者の memex-nix checkout を読みます。

既存 Vault は clone で作るため `initializeVault = false` を指定します。既存ファイルやリンクは保持されます。リンク対象は配布骨格に含まれる静的ファイルです。`.obsidian/`、`.gitattributes`、`.gitkeep` は初回コピーの対象です。この構成ではコピー用の activation を生成しません。
