# Vault の骨格を編集する

設計は [Vault の骨格の設計](../architecture/memex-vault-skeleton.md) を参照してください。

1. `clone-repos` で Vault と memex-nix を用意し、Home Manager の設定を適用します。
2. ハブの Dev モードで **Memex** を ON にするか、`dotfiles-mode on memex` を実行します。
3. `~/sagyo/memex-nix/skeleton/` のテンプレートや運用ルールを編集します。対応する Vault 内のリンクもその変更を参照します。
4. 通常モードに戻すには `dotfiles-mode off memex` を実行します。設定を適用したときも通常モードに戻ります。

既存の Vault に同名のファイルがある場合は、差分を確認して共有したい変更を memex-nix 側へ移し、元のファイルを Vault の外に退避してください。次の設定適用で空いたパスにリンクが作られます。Vault の Git では移行対象を追跡から外し、絶対パスのリンクがコミットされないように除外します。

memex-nix の変更を公開した後は、[flake.nix](../../flake.nix) の `memex-nix.url` を `github:khimoo/memex-nix` に戻し、`nix flake update memex-nix` で固定する版を更新します。
