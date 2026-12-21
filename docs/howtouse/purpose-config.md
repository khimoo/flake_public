# 利用目的ごとの設定

[設計と保証の範囲](../architecture/purpose-config.md) · [変更の検証](validation.md)

## 利用目的を選ぶ・外す

[hosts/purposes.dsl](../../hosts/purposes.dsl) を開き、`select { ... }` ブロックに規則の呼び出しを追加・削除します。

- 機械全体の設定（`personal_pc(nixos-desktop)`、`local_llm(nixos-desktop)` など）は、マシン名を 1 つ渡します。
- 特定の人のホームやアカウントに関わる設定（`programming(nixos-desktop, pomu)` など）は、マシン名とユーザー名を渡します。
- 複数ホストで共通する塊は、同じファイルの上位規則（`base_nixos(m)`、`admin_user(m, u)`、`personal_workstation_user(m, u)`）にまとめています。
- 単一母艦を持つ自分用サービス（`xsaved`、`aiboard`、`builds` など）の配置は、`service_host(<サービス>)` と `service_user(<サービス>)` の事実で 1 か所に定義します。

ホストの `modules` に書いた設定は、利用目的を外しても残ります。他の利用目的や他のユーザーが同じシステム設定を必要としているときも、その設定は残ります。

`home_manager = false` のユーザーは、システム側だけの規則を選べます。ホームの設定（`home.*` の要求や `home.unsafe`）を求める規則を選ぶと評価が止まります（[ホームを誰が管理するか](users.md#ホームを誰が管理するか)）。

## 運用と権限の規則

次の規則は自動では入りません。[hosts/purposes.dsl](../../hosts/purposes.dsl) でホスト・ユーザーごとに選びます（全ホスト共通のものは `base_nixos(m)` と `admin_user(m, u)` にまとめています）。

| マシンの規則 | 内容 |
|---|---|
| `japanese_environment(m)` | 時刻帯 `Asia/Tokyo` と locale `ja_JP.UTF-8`。右辺は `timezone(m, "Asia/Tokyo")` と `locale(m, "ja_JP.UTF-8")` |
| `maintain_nix_store(m)` | Nix store の重複をまとめ、古い世代を自動で削除する（`automatic_gc(m)` を含む） |
| `low_priority_nix(m)` | Nix のビルドや GC が、ほかの作業に CPU とディスク I/O を譲る |
| `sudo_ssh_agent(m)` | `sudo` に `SSH_AUTH_SOCK` を引き継ぐ |
| `passwordless_administration(m)` | `wheel` 全員にパスワードなしの sudo を許可し、Nix の `trusted-users` に `@wheel` を追加する。OCI で選んでいる |
| `home_manager_cli(m)` | `home-manager` コマンド |
| `allow_unfree(m)` | unfree のパッケージを許可する |
| `clean_tmp_on_boot(m)` | 起動時に `/tmp` を空にする。`nixos-desktop` と `nixos-spin713` で選んでいる |

| ユーザーの規則 | 内容 |
|---|---|
| `system_administration(m, u)` | `wheel` グループに入れる |
| `passwordless_rebuild(m, u)` | `nixos-rebuild` をパスワードなしの `sudo` で実行できる。`system_administration(m, u)` を含む |
| `network_manager_access(m, u)` | `networkmanager` グループに入れる。NetworkManager 自体は有効にしない |

権限を外すときの注意は[管理者権限](users.md#管理者権限)を参照してください。

旧形式のホスト宣言では、次の項目を削除してから DSL で対応する規則を選びます。これらの項目が残っていると評価が止まります。

| 廃止した項目 | 移行先 |
|---|---|
| ホストの `purposes`、ユーザーの `purposes` | [hosts/purposes.dsl](../../hosts/purposes.dsl) の `select { ... }` に書く |
| ホストの `timezone`、`locale` | `timezone(m, ...)`、`locale(m, ...)` を選ぶ |
| ユーザーの `admin` | `true` と同じ設定には `passwordless_rebuild(m, u)` を選ぶ。`false` は項目を削除する |
| ユーザーの `extra_groups`、`shell` | `account.extraGroups(m, u)`、`account.shell(m, u)` を要求する規則を選ぶ。既定のシェルなら項目を削除する |

## 十分条件を編集する

[props/](../../props/) 配下の DSL ファイルはすべて一つの名前空間に読み込まれます。別のファイルの規則も名前で呼べます。定義の重複はエラーです。[GUI の例](../../props/gui/gui.dsl) では、Kitty の選択でフォントの設定とパッケージの導入を一緒に要求します。

````text
kitty(m, u) <= {
  dotfiles_mode(m, u), fonts(m, u),
  pkgs.kitty in home.home.packages(m, u),
  home.unsafe(m, u) ```nix
    import ./kitty.home.nix
  ```
}
fonts(m, u) <= { font_preference(m, u, "PlemolJP Console NF") }
````

- option は適用先を表す名前から書き始め、末尾の括弧にターゲットを渡します。NixOS は `nixos.<option>(m)`、OS アカウント（`users.users.<u>`）は `account.<option>(m, u)`、Home Manager は `home.<option>(m, u)` です。
- 選んだ人のユーザー名 `u` はそのまま値として使えます（例: `nixos.wsl.defaultUser(m) = u`）。
- 選んだ人をグループに入れるだけなら、`"audio" in account.extraGroups(m, u)` と書きます。手書きのモジュールは要りません。
- 左辺で束縛した識別子（`m`、`u`、`name` など）は変数、それ以外の裸の識別子（`nixos-desktop`、`pomu` など）は文字列と同じ定数記号として扱われます。
- リストに一つ追加するときは `in` または逆向きの `has` を使います。フォントのように順番も指定するときは `=` でリスト全体を指定します。
- GPU や KVM のような実機の条件は書けません。その機械で動く利用目的や事実を選んでください（[分担](../architecture/purpose-config.md#利用目的とホストのモジュールの分担)）。

## 手書きのモジュールを追加する

DSL と同じディレクトリにファイルを置き、規則の右辺に、そのファイルを import する `unsafe` のコードブロックを加えます。閉じる ```` ``` ```` は行頭に置きます。インデントは自由です。後ろに別の要求が続くときは改行するか閉じた直後にカンマを書きます。短いモジュールは、ファイルを作らずにブロックの中へ直接書けます。

- `home.unsafe(m, u)` は `m` 上の `u` の Home Manager に読み込まれます。
- `nixos.unsafe(m)` は `m` の NixOS に読み込まれます。同じ規則を複数の人が選んでも、引数が同じなら一度だけです。
- `account.unsafe(m, u)` は `m` 上の `users.users.<u>` に読み込まれます。

選んだ人ごとに違うシステム設定は、マシン名 `m` の後ろにユーザー名 `u` を引数で渡します。

````text
mimikopi(m, u) <= {
  nixos.unsafe(m, u) ```nix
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

引数を複数渡すときは `nixos.unsafe(m, u, "値")` や `home.unsafe(m, u, service_host(xsaved))` のように並べ、Nix の側も同じ順に余剰引数を受け取ります。コードブロックの中の変数名は置き換わりません。値は括弧に書いたものだけが渡ります。

ファイル名の `.home.nix`、`.nixos.nix`、`.user.nix` は、用途を読む人に伝えるためのものです。適用先は変わりません（[設計](../architecture/purpose-config.md#手書きのモジュールの適用先)）。

[Kitty の実装](../../props/gui/kitty.home.nix) のように、通常のモジュール引数を使います。補助ファイルは入口から相対パスで読みます。`props/` の中のファイルなら、DSL に列挙する必要はありません。`props/` の外のファイルは、[`from` に含まれるもの](../architecture/purpose-config.md#from-が読む範囲)だけを読めます。手書きの設定が別の機能を必要とする場合、その規則を右辺に加えます。`config` から値を読んでも、その機能は選択されません。

## 変更の影響範囲を確認する

```sh
scripts/purposes.sh why nixos-desktop 'personal_pc("nixos-desktop")'
scripts/purposes.sh why nixos-desktop pomu 'kitty("nixos-desktop", "pomu")'
scripts/purposes.sh explain nixos-desktop 'kitty("nixos-desktop", "pomu")'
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
