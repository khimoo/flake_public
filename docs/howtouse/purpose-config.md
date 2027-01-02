# 利用目的ごとの設定

[設計と保証の範囲](../architecture/purpose-config.md) · [変更の検証](validation.md)

## 利用目的を選ぶ・外す

[hosts/purposes.dsl](../../hosts/purposes.dsl) を開き、`select { ... }` ブロックに規則の呼び出しを追加・削除します。

- 機械全体の設定（`personal_pc(nixos-desktop)`、`local_llm(nixos-desktop)` など）は、マシン名を 1 つ渡します。
- 特定の人のホームやアカウントに関わる設定（`programming(nixos-desktop, pomu)` など）は、マシン名とユーザー名を渡します。
- 複数ホストで共通する塊は、同じファイルの上位規則（`base_nixos(m)`、`admin_user(m, u)`、`personal_workstation_user(m, u)`）にまとめています。
- 単一母艦を持つ自分用サービス（`xsaved`、`aiboard`、`builds` など）の配置は、`service_host(<サービス>)` と `service_user(<サービス>)` の事実で 1 か所に定義します。

ホストの `imports` に書いた設定は、利用目的を外しても残ります。他の利用目的や他のユーザーが同じシステム設定を必要としているときも、その設定は残ります。

Home Manager の管理外のユーザー（ホストのファイルの `home-manager.users` に挙げない人）は、システム側だけの規則を選べます。ホームの設定（`home.*` の要求や `home.unsafe`）を求める規則を選ぶと、ホストの assertion（`!(config.home-manager.users ? <名前>)`）が評価を止めます（[ホームを誰が管理するか](users.md#ホームを誰が管理するか)）。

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
- option の名前に `.` や `/` を含む部分があるときは、Nix と同じように引用符で囲みます（例: `nixos.boot.kernel.sysctl."vm.swappiness"(m) = 180`）。
- 選んだ人のユーザー名 `u` はそのまま値として使えます（例: `nixos.wsl.defaultUser(m) = u`）。
- 選んだ人をグループに入れるだけなら、`"audio" in account.extraGroups(m, u)` と書きます。手書きのモジュールは要りません。
- 左辺で束縛した識別子（`m`、`u`、`name` など）は変数、それ以外の裸の識別子（`nixos-desktop`、`pomu` など）は文字列と同じ定数記号として扱われます。
- リストに一つ追加するときは `in` または逆向きの `has` を使います。フォントのように順番も指定するときは `=` でリスト全体を指定します。
- GPU や KVM のような実機の条件は書けません。その機械で動く利用目的や事実を選んでください（[分担](../architecture/purpose-config.md#利用目的とホストのモジュールの分担)）。

## 手書きのモジュールを追加する

決まった値を入れるだけの設定は、モジュールにせず、上の要求として書きます（[理由](../architecture/purpose-config.md#要求と-unsafe-の分担)）。

DSL と同じディレクトリにファイルを置き、規則の右辺に、そのファイルを import する `unsafe` のコードブロックを加えます。閉じる ```` ``` ```` は行頭に置きます。インデントは自由です。後ろに別の要求が続くときは改行するか閉じた直後にカンマを書きます。短いモジュールは、ファイルを作らずにブロックの中へ直接書けます。

- `home.unsafe(m, u)` は `m` 上の `u` の Home Manager に読み込まれます。
- `nixos.unsafe(m)` は `m` の NixOS に読み込まれます。同じ規則を複数の人が選んでも、引数が同じなら一度だけです。
- `account.unsafe(m, u)` は `m` 上の `users.users.<u>` に読み込まれます。

選んだ人ごとに違うシステム設定は、マシン名 `m` の後ろにユーザー名 `u` を引数で渡します。

````text
mimikopi(m, u) <= {
  nixos.unsafe(m, u, data_device(m), mimikopi_data_subvolume(m)) ```nix
    import ./mimikopi.user.nix
  ```,
  home.unsafe(m, u, mimikopi_hsa_override(m)) ```nix
    import ./mimikopi.home.nix
  ```
}
````

`mimikopi.user.nix` は、名前と事実を受け取ってモジュールを返す関数にします（[実装](../../props/media/mimikopi.user.nix)）。

```nix
name: data_device: subvolume:
{ config, ... }:
{
  # config.users.users.${name}.home などを使う設定
  fileSystems."${config.users.users.${name}.home}/.local/share/mimikopi" = {
    device = data_device;
    fsType = "btrfs";
    options = [ "subvol=${subvolume}" "nofail" ];
  };
}
```

引数を複数渡すときは `nixos.unsafe(m, u, "値")` や `home.unsafe(m, u, service_host(xsaved))` のように並べ、Nix の側も同じ順に余剰引数を受け取ります。コードブロックの中の変数名は置き換わりません。値は括弧に書いたものだけが渡ります。

ファイル名の `.home.nix`、`.nixos.nix`、`.user.nix` は、用途を読む人に伝えるためのものです。適用先は変わりません（[設計](../architecture/purpose-config.md#手書きのモジュールの適用先)）。

[Kitty の実装](../../props/gui/kitty.home.nix) のように、通常のモジュール引数を使います。補助ファイルは入口から相対パスで読みます。`props/` の中のファイルなら、DSL に列挙する必要はありません。`props/` の外のファイルは、[`from` に含まれるもの](../architecture/purpose-config.md#from-が読む範囲)だけを読めます。手書きの設定が別の機能を必要とする場合、その規則を右辺に加えます。`config` から値を読んでも、その機能は選択されません。

## 利用目的の根拠を調べる

[purposes](https://github.com/khimoo/purposes) の CLI を、このリポジトリのルートで実行します。`--props PATH` には、DSL ファイルか、DSL ファイルを置いたディレクトリを渡します。`why` と `remove` の結果を JSON で受け取るときは、`--json` を付けます。

### 設定がある理由を調べる

`why <ホスト> <option>` は、その option を要求する規則と、その規則を必要とする `select` の呼び出しを、全ホストから探して表示します。

```sh
nix run github:khimoo/purposes#default -- why nixos-oci services.postgresql.enable --props props --props hosts
```

Home Manager の option を調べるときは、`--user <ユーザー>` を付けます。`home-manager.users.<ユーザー>.<option>` と書いても同じです。

```sh
nix run github:khimoo/purposes#default -- why nixos-desktop programs.git.enable --user pomu --props props --props hosts
```

`unsafe` の Nix モジュールが設定する option も調べるときは、`--flake .` を付けます。CLI は `nixosConfigurations.<ホスト>` を評価し、option を定義した `unsafe` ブロックと、そのブロックを必要とする `select` の呼び出しを表示します。ホストの構成を評価するので、[評価に使うマシン](validation.md#変更範囲に応じた検証の選択)で実行します。

```sh
nix run github:khimoo/purposes#default -- why nixos-oci services.postgresql.ensureDatabases --props props --props hosts --flake .
```

規則の呼び出しや要求そのものを調べるときは、DSL の書き方で一つだけ渡します。

```sh
nix run github:khimoo/purposes#default -- why 'serve_xsaved(nixos-oci, pomu)' --props props --props hosts
```

### 利用目的を外したときの影響を調べる

[hosts/purposes.dsl](../../hosts/purposes.dsl) の行を消す前に、その呼び出しを `remove` に渡します。`remove` は DSL ファイルを書き換えません。

```sh
nix run github:khimoo/purposes#default -- remove 'xsaved_backup(nixos-oci, pomu)' --props props --props hosts
```

- `removed calls`、`removed settings`、`removed unsafe blocks` には、構成から消える規則の呼び出し、要求、`unsafe` ブロックが出ます。
- `kept calls`、`kept settings`、`kept unsafe blocks` には、ほかの利用目的も必要とするので残るものが出ます。残るものごとに、それを必要とする `select` の呼び出しが、ほかのホストの分も含めて付きます。

この例では `serve_xsaved(nixos-oci, pomu)` が残り、それを必要とする呼び出しに `collect_xsaved(nixos-desktop, pomu)` などが出ます。ホストのファイルや `unsafe` の中で同じ option を設定していると、`removed settings` に出た設定も構成に残ることがあります。行を消した後に、[対象ホストの評価値](#テストと検証)を確認します。

### 全体のレポートを調べる

`why` も `remove` も付けずに実行すると、CLI は全ホストの選択をたどった結果を JSON で出力します。

```sh
nix run github:khimoo/purposes#default -- --props props --props hosts
nix run github:khimoo/purposes#default -- --props props --props hosts --candidate 'serve_outbound_proxy(nixos-desktop, pomu)'
```

`roots` は `select` の呼び出し、`conflicts` は要求どうしの矛盾です。`closure` は、選んだ利用目的の要求だけで条件がそろう呼び出しです。

`--candidate` に渡した呼び出しは、選択に加えずに分析されます。その呼び出しが `closure` にあれば、`select` に足しても要求は増えません。レポートに出るのは、`select` か `--candidate` からたどれる呼び出しだけです。どこからも選ばれていない規則は、DSL を検索して探します。

## テストと検証

`bash scripts/check.sh` で構成を検査します。全体の変更ではデスクトップで `bash scripts/check.sh --full` を実行します。設定の削除は差分と対象ホストの評価値を確認します。確認後の適用手順は [README](../../README.md#セットアップ適用) にあります。
