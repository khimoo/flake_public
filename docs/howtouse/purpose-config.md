# ユーザーが選ぶ利用目的ごとの設定

[設計と保証の範囲](../architecture/purpose-config.md) · [変更の検証](validation.md)

## 利用目的を選ぶ・外す

[hosts/](../../hosts/) の対象ホストの `default.nix` を開き、使う人の `users` の項目で `purposes` に規則名を追加します。外すときは同じ項目から削除します。空のリストでも `machine` が要求する設定は残ります。他の利用目的や他のユーザーが同じシステム設定を必要としているときも、その設定は残ります。

## 十分条件を編集する

ホストの `props = [ ../../props ];` は配下の DSL ファイルを再帰的に読みます。別のファイルの規則も名前で呼べます。定義の重複はエラーです。[GUI の例](../../props/gui/gui.dsl) では、Kitty の選択でフォントの設定とパッケージの導入を一緒に要求します。

```text
kitty <= { unsafe("kitty.home.nix"), dotfiles_mode, fonts, pkgs.kitty in home.home.packages }
fonts <= { font_preference("PlemolJP Console NF") }
```

- NixOS の option には `nixos.`、Home Manager には `home.` を付けます。`home.home.packages` は Home Manager の `home.packages` を指します。
- リストに一つ追加するときは `in` または逆向きの `has` を使います。フォントのように順番も指定するときは `=` でリスト全体を指定します。
- 機械の条件は、たとえば `assume("x86_64_linux")` と書きます。[機械の規則](../../props/machines/machines.dsl)からその事実に到達できることを確認します。選択する機能の右辺に事実を直接足しても仮定の検査を通せません。

## 手書きのモジュールを追加する

DSL と同じディレクトリにファイルを置き、規則の右辺に `unsafe("ファイル名")` を加えます。複数の適用先があれば、それぞれの入口を列挙します。

- `*.home.nix` は選んだ人の Home Manager に読み込まれます。
- `*.nixos.nix` はホストにつき一度読み込まれます。
- `*.user.nix` は選んだ人ごとに NixOS に読み込まれます。ユーザーごとのグループ所属などに使います。

[Kitty の実装](../../props/gui/kitty.home.nix) のように、通常のモジュール引数を使います。補助ファイルは入口から相対パスで読みます。補助ファイルを DSL に列挙する必要はありません。手書きの設定が別の機能を必要とする場合、その規則を右辺に加えます。`config` から値を読んでも、その機能は選択されません。

## 変更の影響範囲を確認する

```sh
scripts/purposes.sh why nixos-desktop pomu kitty
scripts/purposes.sh explain nixos-desktop kitty
scripts/purposes.sh affected props/gui/kitty.home.nix
```

`why` はユーザーの選択理由を最短経路の一つで表示します。末尾の option 一覧はホスト上の全ユーザー分です。`explain` は宣言位置、要求する規則、仮定、逆向きの参照を表示します。どのホストからも選ばれない規則は DSL を検索してください。

`affected` はファイル参照から関連する規則とホストを推定します。DSL やホスト宣言の変更、参照元が分からない変更では `ALL` を返します。結果だけでテストを省略しないでください。

## 命題のつながりと option をグラフで見る

```sh
scripts/purposes.sh graph /tmp/purposes.html
```

生成したファイルをブラウザで開き、ホストとユーザーを選びます。モジュールの定義とマージ後の設定値を区別してください。HTML にはローカルの構成とファイル内容が入るため、公開しないでください。

## テストと検証

`bash scripts/check.sh` で構成を検査します。全体の変更ではデスクトップで `bash scripts/check.sh --full` を実行します。設定の削除は差分と対象ホストの評価値を確認します。確認後の適用手順は [README](../../README.md#セットアップ適用) にあります。
