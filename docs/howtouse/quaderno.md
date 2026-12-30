# 本棚・机・QUADERNO の同期と復元

[利用目的](../../hosts/purposes.dsl) で `reading_in_memex` を選択した PC で使います。以下のパスは [Vault 直下](../architecture/quaderno.md) からの相対パスです。切り替え後はログインし直してください。

## 普段の使い方

1. PDF は `Library/`、作業中の訳文やコードは `Desks/作業名/` に置きます。作業専用の PDF を机に置いても構いません。
2. `book-map` を起動し、作業フォルダを選びます。＋ボタンかドラッグで資料を置くと、配置と参照先がその机の `.bookmap.json` に保存されます。
3. 持ち出す PDF のシンボリックリンクを `QUADERNO/` に作ります。たとえば Vault 直下で `ln -sr Library/本.pdf QUADERNO/本.pdf` を実行します。端末側でリンクに対応する PDF を改名しても、原本名は変わりません。
4. PC と端末で文書を閉じ、同じ LAN で `quaderno-sync sync` を実行します。ペアリング済みの Bluetooth を使う場合は `--bluetooth` を付けます。端末で開いている文書を判別できないため、端末との同期は手動です。

端末で作ったノートは `QUADERNO/` に通常の PDF として届きます。日次バックアップに含めるには、端末との同期後に PDF を Library に移し、元の場所にリンクを作ります。内容を変更せずにもう一度 `quaderno-sync sync` を実行し、対応を確定します。

## 原本を移すとき・別の PC で続けるとき

机に置いた PDF を本棚に移すときは、Book Map で机を閉じてから Obsidian で移動します。Book Map Links が机の参照先を書き換えます。[机の移動と改名](https://github.com/khimoo/memex-nix/tree/main/packages/book-map#obsidian-で資料を移動改名する)も参照してください。

- 配置と訳文は Git で共有します。PDF は約5分ごとに同期します。すぐに続ける場合は、作業した PC、次に使う PC の順に `library-sync sync` を実行します。
- 端末の手書きも共有する場合は、送信側で先に `quaderno-sync sync` を実行します。`QUADERNO/` にだけある通常の PDF は PC 間の同期対象外です。
- 原本の移動後は、移動先の PDF が届いてから端末と同期します。リンクの自動修復に対応した版では、[文書 ID で原本を探します](https://github.com/khimoo/memex-nix/tree/main/packages/quaderno-sync#原本を移動改名したとき)。

## 状態確認と復元

- 本棚の状態確認、復元、新しい PC の準備は [Drive 同期の手順](./memex-drive-sync.md)に従います。
- `quaderno-sync status` は端末の PDF 件数を表示します。リンクを外した後に `quaderno-sync sync --allow-removals` を実行すると、未変更の削除候補すべてを端末から削除します。端末に `Reading.sync.lock` が残ったら、両 PC の同期が停止し、フォルダが空であることを確認して取り除きます。
- 新しい PC では端末登録も準備します。
