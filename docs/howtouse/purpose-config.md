# 利用目的ごとの設定

[設計と保証の範囲](../architecture/purpose-config.md) · [変更の検証](validation.md)

## 利用目的を選ぶ・外す

[hosts/](../../hosts/) の対象ホストの `default.nix` を開き、規則名を次のどちらかに追加します。外すときは同じ場所から削除します。

- 機械全体の設定（`personal_pc`、`maintain_nix_store` など）は、ホストの `purposes`。
- 特定の人のホームやアカウントに関わる設定は、`users.<名前>.purposes`。

ホストの `purposes` では、右辺をたどった先も含めてシステム側だけの規則を選べます。`@account`、`@hm`、`@user` を使う規則を書くと評価が止まるので、使う人の `purposes` へ移します。

ホストの `modules` に書いた設定は、利用目的を外しても残ります。他の利用目的や他のユーザーが同じシステム設定を必要としているときも、その設定は残ります。

`home_manager = false` のユーザーは、システム側だけの規則を選べます。ホームの設定を求める規則を選ぶと評価が止まります（[ホームを誰が管理するか](users.md#ホームを誰が管理するか)）。

## 運用と権限の規則

次の規則は自動では入りません。ホストごとに選びます。

| ホストの `purposes` | 内容 |
|---|---|
| `japanese_environment` | 時刻帯 `Asia/Tokyo` と locale `ja_JP.UTF-8`。右辺は `timezone("Asia/Tokyo")` と `locale("ja_JP.UTF-8")` |
| `maintain_nix_store` | Nix store の重複をまとめ、古い世代を自動で削除する（`automatic_gc` を含む） |
| `low_priority_nix` | Nix のビルドや GC が、ほかの作業に CPU とディスク I/O を譲る |
| `sudo_ssh_agent` | `sudo` に `SSH_AUTH_SOCK` を引き継ぐ |
| `passwordless_administration` | `wheel` 全員にパスワードなしの sudo を許可し、Nix の `trusted-users` に `@wheel` を追加する。OCI で選んでいる |
| `home_manager_cli` | `home-manager` コマンド |
| `allow_unfree` | unfree のパッケージを許可する |
| `clean_tmp_on_boot` | 起動時に `/tmp` を空にする。`nixos-desktop` と `nixos-spin713` で選んでいる |

| ユーザーの `purposes` | 内容 |
|---|---|
| `system_administration` | `wheel` グループに入れる |
| `passwordless_rebuild` | `nixos-rebuild` をパスワードなしの `sudo` で実行できる。`system_administration` を含む |
| `network_manager_access` | `networkmanager` グループに入れる。NetworkManager 自体は有効にしない |

権限を外すときの注意は[管理者権限](users.md#管理者権限)を参照してください。

旧形式のホスト宣言では、次の項目を削除してから対応する規則を選びます。これらの項目が残っていると評価が止まります。

| 廃止した項目 | 移行先 |
|---|---|
| ホストの `timezone`、`locale` | ホストの `purposes` で `timezone(...)`、`locale(...)` を選ぶ |
| ユーザーの `admin` | `true` と同じ設定には `passwordless_rebuild` を選ぶ。`false` は項目を削除する |
| ユーザーの `extra_groups`、`shell` | `@account.extraGroups`、`@account.shell` を要求する規則を選ぶ。既定のシェルなら項目を削除する |

## 十分条件を編集する

ホストの `from = [ ../../props ];` は配下の DSL ファイルを再帰的に読みます。別のファイルの規則も名前で呼べます。定義の重複はエラーです。[GUI の例](../../props/gui/gui.dsl) では、Kitty の選択でフォントの設定とパッケージの導入を一緒に要求します。

````text
kitty <= {
  dotfiles_mode, fonts,
  pkgs.kitty in @hm.home.packages,
  @hm.unsafe ```nix
    import ./kitty.home.nix
  ```
}
fonts <= { font_preference("PlemolJP Console NF") }
````

- option は適用先の変数から書き始めます。NixOS は `@system`、選んだ人の OS アカウント（`users.users.<名前>`）は `@account`、選んだ人の Home Manager は `@hm` です。`@hm.home.packages` は Home Manager の `home.packages` を指します。
- `@user` は選んだ人のユーザー名です。`@system.wsl.defaultUser = @user` のように、値として使います。
- 選んだ人をグループに入れるだけなら、`"audio" in @account.extraGroups` と書きます。手書きのモジュールは要りません。
- `@` の付いた変数は、規則の引数に書かず、呼び出す側からも渡しません。値は選択ごとに決まります。`locale(name)` の `name` のような通常の引数には `@` を付けません。
- リストに一つ追加するときは `in` または逆向きの `has` を使います。フォントのように順番も指定するときは `=` でリスト全体を指定します。
- GPU や KVM のような実機の条件は書けません。その機械で動く利用目的を選んでください（[分担](../architecture/purpose-config.md#利用目的とホストのモジュールの分担)）。

## 手書きのモジュールを追加する

DSL と同じディレクトリにファイルを置き、規則の右辺に、そのファイルを import する `unsafe` のコードブロックを加えます。閉じる ```` ``` ```` は行頭に置きます。インデントは自由です。後ろに別の要求が続くときは閉じた直後にカンマを書きます。短いモジュールは、ファイルを作らずにブロックの中へ直接書けます。

- `@hm.unsafe` は選んだ人の Home Manager に読み込まれます。
- `@system.unsafe` は NixOS に読み込まれます。同じ規則を複数の人が選んでも、引数が同じなら一度だけです。
- `@account.unsafe` は選んだ人の `users.users.<名前>` に読み込まれます。

選んだ人ごとに違うシステム設定は、ユーザー名を引数で渡します。

````text
mimikopi <= {
  @system.unsafe(@user) ```nix
    import ./mimikopi.user.nix
  ```
}
````

`mimikopi.user.nix` は、名前を受け取ってモジュールを返す関数にします。

```nix
name:
{ host, ... }:
let
  user = builtins.head (builtins.filter (u: u.name == name) host.users);
in
{
  # user.home などを使う設定
}
```

引数を複数渡すときは `unsafe(@user, "値")` のように並べ、Nix の側も同じ順に `name: value: { ... }: ...` と受け取ります。コードブロックの中の `@user` や規則の引数は置き換わりません。値は括弧に書いたものだけが渡ります。

ファイル名の `.home.nix`、`.nixos.nix`、`.user.nix` は、用途を読む人に伝えるためのものです。適用先は変わりません（[設計](../architecture/purpose-config.md#手書きのモジュールの適用先)）。

[Kitty の実装](../../props/gui/kitty.home.nix) のように、通常のモジュール引数を使います。補助ファイルは入口から相対パスで読みます。`props/` の中のファイルなら、DSL に列挙する必要はありません。`props/` の外のファイルは、[`from` に含まれるもの](../architecture/purpose-config.md#from-が読む範囲)だけを読めます。手書きの設定が別の機能を必要とする場合、その規則を右辺に加えます。`config` から値を読んでも、その機能は選択されません。

## 変更の影響範囲を確認する

```sh
scripts/purposes.sh why nixos-desktop personal_pc
scripts/purposes.sh why nixos-desktop pomu kitty
scripts/purposes.sh explain nixos-desktop kitty
scripts/purposes.sh affected props/gui/kitty.home.nix
```

`why` は、ユーザー名を省略するとホスト自身の選択を、指定するとそのユーザーの選択を調べます。最短経路の一つと、その選択に対応する option を表示します。`explain` は宣言位置、要求する規則、逆向きの参照を表示します。引数のある `unsafe` は、選んだ人ごとに引数の数を表示し、値は表示しません。どのホストからも選ばれない規則は DSL を検索してください。

`affected` はファイル参照から関連する規則とホストを推定します。DSL やホスト宣言の変更、参照元が分からない変更では `ALL` を返します。結果だけでテストを省略しないでください。

## 命題のつながりと option をグラフで見る

```sh
scripts/purposes.sh graph /tmp/purposes.html
```

生成したファイルをブラウザで開き、ホストとユーザーを選びます。モジュールの定義とマージ後の設定値を区別してください。HTML にはローカルの構成とファイル内容が入るため、公開しないでください。

## テストと検証

`bash scripts/check.sh` で構成を検査します。全体の変更ではデスクトップで `bash scripts/check.sh --full` を実行します。設定の削除は差分と対象ホストの評価値を確認します。確認後の適用手順は [README](../../README.md#セットアップ適用) にあります。
