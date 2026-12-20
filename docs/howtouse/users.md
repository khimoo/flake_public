# ユーザー管理

設計方針については [ユーザー管理](../architecture/users.md) を参照してください。

## ユーザーの追加

ユーザーを追加するには、`hosts/<ホスト>/default.nix` に `users.<ユーザー名>` を追加します。各ユーザーの利用目的は `purposes` で指定します。アカウントは、利用目的を何も選ばなくても作られます。

リポジトリ所有者の設定（Git identity、エージェント設定、秘密情報の配置先など）は [owner.nix](../../hosts/owner.nix) で管理されており、対応する規則（`git_identity`、`agent_config`、`personal_files` など）を選んだユーザーにのみ反映されます。`git_identity` は選んだ人の Git に所有者の名前とメールを設定するので、所有者以外は選びません。

```nix
users.alice = {
  purposes = [
    "network_manager_access"
    "web_procedures"
  ];
  initial_hashed_password = "$6$...";
};
```

管理者にする場合は、[権限の規則](#管理者権限)も選びます。

### ホームを誰が管理するか

| ホームの管理 | 宣言 | ホームを変える人と操作 |
|---|---|---|
| このリポジトリ | `home_manager` を省略（`true`） | 管理者が NixOS と一緒に `nixos-rebuild switch` |
| 本人の flake | `home_manager = false` と、[本人の設定](#自分の-flake-でホームを管理する) | 本人が `home-manager switch`。NixOS の再構築は不要 |
| 管理しない | `home_manager = false` | 本人がファイルを直接編集 |

後の2つは、このリポジトリから見ると同じ宣言です。OS アカウントと、`purposes` で選んだシステム側の設定だけが入ります。Niri やランチャーのようにシステム全体の既定値がある機能は、どの場合も使えます。

`nixos-desktop` の `mase` は `home_manager = false` で `personal_folders` と `network_manager_access` を選んでいます。`personal_folders` は、データ用ディスクのフォルダをホームにマウントするシステム側の設定なので、Home Manager がなくても働きます。

```nix
users.mase = {
  purposes = [
    "network_manager_access"
    "personal_folders"
  ];
  home_manager = false;
  initial_hashed_password = "$6$...";
};
```

このユーザーの `purposes` に、ホームの設定（`@hm.` の要求か `@hm.unsafe`）を求める規則があると、ほかの規則を経由する場合も含めて評価が止まります。入れる先がない設定を黙って捨てないためです。

### パラメータ一覧

ユーザー名は `users.<ユーザー名>` の名前で決まります。項目の中には次の値を書きます。

| キー | 必須/既定値 | 説明 |
|---|---|---|
| `purposes` | `[ ]` | 利用目的のリスト |
| `home_manager` | `true` | Home Manager の管理対象とするか |
| `description` | ユーザー名 | 表示名 |
| `initial_hashed_password` | 未指定 | 初回ログイン用パスワードハッシュ |
| `hashed_password` | 未指定 | rebuild ごとに強制適用されるパスワードハッシュ |

グループと権限の項目はありません。グループに入れるには、`@account.extraGroups` を要求する規則を選びます（[書き方](purpose-config.md#十分条件を編集する)）。

パスワードハッシュは `mkpasswd -m sha-512` コマンドで生成できます。`initial_hashed_password` を使用した場合、初回ログイン後に `passwd` コマンドで変更可能です。

## 個人の設定と機能の選択

チェックアウト先のように規則が読むユーザーごとの値は、ホストのファイルの該当ユーザーの項目に記述します。他ユーザーの設定は引き継がれません。

```nix
users.alice = {
  purposes = [ "programming" ];
  flake_root = "projects/flake_public"; # ホームからの相対パス
};
```

所有者以外の Git の名前とメールは、ユーザーの項目に書いても反映されません。ホームをこのリポジトリで管理する人の分は、ホストの `modules` に挙げたファイルに Home Manager の設定として書きます。本人の flake で管理する人は、次の例のように自分の `home.nix` に書きます。

```nix
home-manager.users.alice.programs.git.settings.user = {
  name = "Alice";
  email = "alice@example.org";
};
```

### LAN内 SSH共有鍵の配置
宅内ホスト間の SSH 接続に使用する共有鍵（`~/.ssh/id_lan`）は、他ホストへ SSH 接続を行うコンポーネント（`use_xsaved`、`remote_build` など）が有効な場合、`lan_ssh_key` を通じてホームディレクトリに配置されます。どのコンポーネントが鍵を要求しているかは、`scripts/purposes.sh explain <ホスト> lan_ssh_key` で `required by` を確認してください（詳細は [利用目的ごとの設定](purpose-config.md#変更の影響範囲を確認する) を参照）。

※ 共有鍵を持つユーザーは他のマシンへもログイン可能になるため、割り当てる `purposes` には注意してください。なお、`remote_build` を選んだユーザーにも共有鍵が配置されます。

### 機能と利用目的（purposes）の指定
- **GUI関連**: ホストの `purposes` の `personal_pc` は、システム側の土台だけを入れます。`gui` や `japanese_input` のようにホームへ入る設定は、使う人の `purposes` で選びます。Home Manager を使わないユーザーも、Niri・ランチャー・通知・ロックはシステム既定を使います。個人の checkout は不要です（[Niri](niri.md)）。詳細は [利用目的ごとの設定](purpose-config.md) および [GUI アプリ](gui-apps.md) を参照してください。
- **音楽制作**: `purposes` に `make_music` を指定すると、該当ユーザーが `audio` グループに追加されます。
- **Windows VM**: VM を使うユーザーは、`windows_vm` を必要とする利用目的（`write_doc_with_windows`、`work_ss`）を自身の `purposes` に指定します（詳細は [Windows VM](windows-vm.md) を参照）。

## 自分の flake でホームを管理する

ホームを自分のリポジトリで管理しながら、このリポジトリの規則を使えます。`mase` が、uv で Python を使う環境を自分で管理する例です。[`use_uv`](../../props/development/programming.dsl) は、ホームの uv の設定と、uv が取得した Python を動かすためのシステムの nix-ld を要求します。uv はホームに入れられますが、nix-ld は管理者しか有効にできません。そこで、ホームを適用するときに、ホストが nix-ld を約束しているかを確かめます。

### 1. 管理者がホストの設定を用意する

ホストの `purposes` に `nix_ld` を加え、NixOS を適用します。すでにほかの選択から `nix_ld` が入っているホストでは不要です。`home-manager` コマンドのために、`home_manager_cli` も選んでおきます。

```nix
# hosts/<ホスト>/default.nix の、users の外にある purposes
purposes = [ "personal_pc" "nix_ld" ]; # ほかの選択は省略
```

約束している設定は、ホストの誰でも読めます。

```sh
cat /run/current-system/etc/purposes/requirements.json
# {"facts":[{"op":"set","path":"programs.nix-ld.enable","value":true}],"version":1}
```

### 2. 自分のリポジトリを作る

flake は全 NixOS ホストで有効です。`~/home-config` に次の3つのファイルを置きます。

`flake.nix`:

```nix
{
  inputs.flake_public.url = "github:khimoo/flake_public";
  outputs =
    { flake_public, ... }:
    {
      homeConfigurations.mase = flake_public.lib.homeConfiguration {
        system = "x86_64-linux";
        user.name = "mase";
        props = [ ./mine.dsl ];
        purposes = [ "my_python" ];
        modules = [ ./home.nix ];
      };
    };
}
```

`mine.dsl`（自分の規則）:

```text
my_python <= { use_uv, pkgs.ripgrep in @hm.home.packages }
```

`home.nix`:

```nix
{
  home.stateVersion = "26.11"; # 最初に使った版のまま変えない
  programs.git = {
    enable = true;
    settings.user.name = "mase";
    settings.user.email = "mase@example.org";
  };
}
```

| 引数 | 内容 |
|---|---|
| `system` | ホームを使う機械の system |
| `user` | `name` は必須。`home` は `/home/<name>`（macOS は `/Users/<name>`）が既定。`flake_root` のように規則が読むユーザーごとの値もここに書く |
| `purposes` | 選ぶ規則。空でもよい |
| `props` | 自分の DSL ファイルかディレクトリ（省略可）。DSL の `unsafe` が import するファイルも、ここに並べるか、指定したディレクトリの中に置く。このリポジトリの `props/` と一つの名前空間になり、同じ名前を定義するとエラー |
| `modules` | 通常の Home Manager モジュール（省略可） |

既存の規則だけでよければ、`mine.dsl` と `props` の行を省き、`purposes = [ "use_uv" ];` と書けます。この場合、例で追加した ripgrep は入りません。

### 3. 確かめてから適用する

```sh
cd ~/home-config
home-manager switch -n --flake . && home-manager switch --flake .
```

最初の評価では、DSL のコンパイラと確認用のプログラムをビルドします。管理していない同名のファイルがあると Home Manager は止まります。退避してよければ `-b bak` を付けます。

この例を適用すると `git` も入ります。`git init` で履歴を残し始めた後は、flake は Git が知らないファイルを読まないので、ファイルを足したら `git add` してから適用します。

以後は自分のファイルを編集して `home-manager switch --flake .` を実行します。管理者の作業も NixOS の再構築も要りません。規則とパッケージは `nix flake update flake_public` を実行したときに新しくなります。

### 条件が合わないとき

ホームのファイル、パッケージ、サービスを変える前に止まり、足りない option の名前が出ます。

| メッセージ | 状態 | すること |
|---|---|---|
| `cannot read published requirements` | 確認できない。約束のファイルがない | 今の NixOS の世代がこの仕組みより古いか、NixOS ではない |
| `no published requirement for this path` | 未確認。実際に有効かどうかは分からない | 管理者に、その option を要求する規則を選び、公開してもらう（[公開の設定](../architecture/purpose-config.md#ホームだけの構成と-nixos-の約束)） |
| `the published requirement does not imply this one` | 約束と要求が違う | 規則を選び直すか、管理者と値を決める |
| `the NixOS configuration of this host already manages the home` | NixOS 側が同じホームを管理している | どちらか一方にする |

`-n` を付けずに止まった場合、`home-manager` は適用の前に世代の番号を進めているので、`home-manager generations` の先頭は適用されていない世代です。原因を直して再び switch するか、`home-manager switch --rollback` で前の世代に戻します。`-n` なら世代も増えません。

評価の段階で止まるものもあります。`@system.unsafe` か `@account.unsafe` を必要とする規則は、約束と比べられる値がないので選べません。パッケージを含む `@system.` と `@account.` の要求も同じです。所有者の値や他のホストの選択を読む規則（`git_identity` など）は、`owner` や `selections` がないというエラーになります。

### 世代を戻すとき

- ホームの世代を戻すと、その世代が持つ条件を、今動いている NixOS に対して確かめ直します。
- NixOS の世代を変えても、適用済みのホームは確かめ直しません。管理者が `nix_ld` を外せば、ホームはそのままで、uv の Python だけが動かなくなることがあります。NixOS を変えた後は `home-manager switch -n --flake .` で確かめます。
- 比べる相手は `/run/current-system` です。`nixos-rebuild boot` で用意しただけの世代は、再起動するまで対象になりません。

## 管理者権限

ホストの `users.<名前>.purposes` で、その人に付与する権限を選びます。実際の権限は、他の規則や NixOS モジュールの設定も合わせて決まります。

| 規則 | 権限 |
|---|---|
| `system_administration` | `wheel` グループに入り、`sudo` を使える |
| `passwordless_rebuild` | `/run/current-system/sw/bin/nixos-rebuild` をパスワードなしの `sudo` で実行できる。`system_administration` を含む |

`passwordless_rebuild` は、実質的に root 権限を渡します（[理由](../architecture/users.md#nixos-rebuild-の-nopasswd)）。管理者として信頼できる人にだけ選びます。

選べるのは、ホストの宣言を編集して NixOS を適用できる管理者です。`home_manager = false` の人が自分の flake で選んでも、権限は増えません。

### 管理者権限を外すとき

管理者が一人もいなくなっても、評価は止まりません。変更前に、次のどちらかで戻せることを確かめてください。

- `system_administration` を選んだ別のアカウントでログインし、`sudo` を使える。
- 起動メニューから前の世代を起動できる。WSL では、Windows から `wsl -u root` で root になれる。

`passwordless_rebuild` が残っていると、`system_administration` を一覧から消しても `wheel` に入ります。両方を外したら、switch の前に対象のホストとユーザーに合わせて次の設定を確認します。

```sh
nix eval --json .#nixosConfigurations.nixos-desktop.config --apply 'c: {
  groups = c.users.users.pomu.extraGroups;
  inherit (c.security.sudo) extraRules extraConfig wheelNeedsPassword;
  inherit (c.nix.settings) trusted-users;
}'
```

- `wheel` や個別の sudo 許可に加え、`trusted-users` に本人や所属グループが残っていないか確認します。Nix の [trusted-users](https://nix.dev/manual/nix/2.35/command-ref/conf-file.html#conf-trusted-users) は実質的に root 権限を持ちます。`serve_builds`、`serve_workspace`、`remote_build` は本人を、OCI の `passwordless_administration` は `@wheel` を追加します。
- [NixOS-WSL の既定ユーザー](../architecture/wsl.md) は、`purposes` を空にしても `wheel` と `trusted-users` に残ります。
