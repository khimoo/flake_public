# ユーザー管理

設計方針については [ユーザー管理](../architecture/users.md) を参照してください。

## ユーザーの追加

ユーザーを追加するには、`hosts/<ホスト>/default.nix` に `users.<ユーザー名>` を追加し、[hosts/purposes.dsl](../../hosts/purposes.dsl) の `select { ... }` にそのユーザーの利用目的を書きます。アカウントは、利用目的を何も選ばなくても作られます。

リポジトリ所有者の設定（Git identity、エージェント設定、秘密情報の配置先など）は [owner.nix](../../hosts/owner.nix) で管理されており、対応する規則（`git_identity`、`agent_config`、`personal_files` など）を選んだユーザーにのみ反映されます。`git_identity` は選んだ人の Git に所有者の名前とメールを設定するので、所有者以外は選びません。

```nix
# hosts/<ホスト>/default.nix
users.alice = {
  initial_hashed_password = "$6$...";
};
```

```text
# hosts/purposes.dsl の select ブロック
network_manager_access(my-host, alice)
web_procedures(my-host, alice)
```

管理者にする場合は、[権限の規則](#管理者権限)も選びます。

### ホームを誰が管理するか

| ホームの管理 | 宣言 | ホームを変える人と操作 |
|---|---|---|
| このリポジトリ | `home_manager` を省略（`true`） | 管理者が NixOS と一緒に `nixos-rebuild switch` |
| 本人の flake | `home_manager = false` と、[本人の設定](#自分の-flake-でホームを管理する) | 本人が `home-manager switch`。NixOS の再構築は不要 |
| 管理しない | `home_manager = false` | 本人がファイルを直接編集 |

後の2つは、このリポジトリから見ると同じ宣言です。OS アカウントと、DSL で選んだシステム側の設定だけが入ります。Niri やランチャーのようにシステム全体の既定値がある機能は、どの場合も使えます。

`nixos-desktop` の `mase` は `home_manager = false` で、`hosts/purposes.dsl` から `personal_folders(nixos-desktop, mase)` と `network_manager_access(nixos-desktop, mase)` を選んでいます。`personal_folders` は、データ用ディスクのフォルダをホームにマウントするシステム側の設定なので、Home Manager がなくても働きます。

```nix
users.mase = {
  home_manager = false;
  initial_hashed_password = "$6$...";
};
```

このユーザーに対してホームの設定（`home.*` の要求か `home.unsafe`）を求める規則を選ぶと、ほかの規則を経由する場合も含めて評価が止まります。入れる先がない設定を黙って捨てないためです。

### パラメータ一覧

ユーザー名は `users.<ユーザー名>` の名前で決まります。項目の中には次の値を書きます。

| キー | 必須/既定値 | 説明 |
|---|---|---|
| `home_manager` | `true` | Home Manager の管理対象とするか |
| `description` | ユーザー名 | 表示名 |
| `initial_hashed_password` | 未指定 | 初回ログイン用パスワードハッシュ |
| `hashed_password` | 未指定 | rebuild ごとに強制適用されるパスワードハッシュ |

グループと権限の項目はありません。グループに入れるには、`account.extraGroups(m, u)` を要求する規則を選びます（[書き方](purpose-config.md#十分条件を編集する)）。

パスワードハッシュは `mkpasswd -m sha-512` コマンドで生成できます。`initial_hashed_password` を使用した場合、初回ログイン後に `passwd` コマンドで変更可能です。

## 個人の設定と機能の選択

チェックアウト先のように規則が読むユーザーごとの値は、ホストのファイルの該当ユーザーの項目に記述します。他ユーザーの設定は引き継がれません。

```nix
users.alice = {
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
宅内ホスト間の SSH 接続に使用する共有鍵（`~/.ssh/id_lan`）は、他ホストへ SSH 接続を行う規則（`use_xsaved`、`remote_build`、`ssh_route` など）が有効な場合、`lan_ssh_key` を通じてホームディレクトリに配置されます。鍵を要求する規則は DSL から調べられます。例えば `ssh_route`（[ssh.dsl](../../props/network/ssh.dsl)）と `sshfs_editing`（[sshfs.dsl](../../props/editor/sshfs/sshfs.dsl)）が `lan_ssh_key` を要求します。

※ 共有鍵を持つユーザーは他のマシンへもログイン可能になるため、割り当てる利用目的には注意してください。なお、`remote_build` を選んだユーザーにも共有鍵が配置されます。

### 機能と利用目的（purposes）の指定
- **GUI関連**: `personal_pc(m)` はシステム側の土台だけを入れます。`gui(m, u)` や `japanese_input(m, u)` のようにホームへ入る設定は、使うユーザー向けに選びます。Home Manager を使わないユーザーも、Niri・ランチャー・通知・ロックはシステム既定を使います。個人の checkout は不要です（[Niri](niri.md)）。詳細は [利用目的ごとの設定](purpose-config.md) および [GUI アプリ](gui-apps.md) を参照してください。
- **音楽制作**: `make_music(m, u)` を指定すると、該当ユーザーが `audio` グループに追加されます。
- **Windows VM**: VM を使うユーザーは、`windows_vm(m, u)` を必要とする利用目的（`write_doc_with_windows`、`work_ss`）を選びます（詳細は [Windows VM](windows-vm.md) を参照）。

## 自分の flake でホームを管理する

ホームを自分のリポジトリで管理しながら、このリポジトリのホーム向け規則（`git`、`shell`、`dev_tools` など `home.*` のみを使う規則）を使えます。

### 1. 自分のリポジトリを作る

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
        from = [ ./mine.dsl ];
        modules = [ ./home.nix ];
      };
    };
}
```

`mine.dsl`（自分の規則と選択）:

```text
my_cli(m, u) <= {
  shell(m, u)
  git(m, u)
  pkgs.ripgrep in home.home.packages(m, u)
}

select { my_cli(local, mase) }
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
| `machine` | `select` で使うマシン名（既定は `"local"`） |
| `user` | `name` は必須。`home` は `/home/<name>`（macOS は `/Users/<name>`）が既定。`flake_root` のように規則が読むユーザーごとの値もここに書く |
| `from` | `select { ... }` を含む自分の DSL ファイルかディレクトリ。`unsafe` が import するファイルも、ここに並べるか、指定したディレクトリの中に置く。このリポジトリの `props/` と一つの名前空間になり、同じ名前を定義するとエラー |
| `props` | 追加の規則ファイル・ディレクトリ（省略可） |
| `facts` | DSL に渡す追加の事実（省略可） |
| `modules` | 通常の Home Manager モジュール（省略可） |

### 2. 確かめてから適用する

```sh
cd ~/home-config
home-manager switch -n --flake . && home-manager switch --flake .
```

管理していない同名のファイルがあると Home Manager は止まります。退避してよければ `-b bak` を付けます。

以後は自分のファイルを編集して `home-manager switch --flake .` を実行します。管理者の作業も NixOS の再構築も要りません。規則とパッケージは `nix flake update flake_public` を実行したときに新しくなります。

### 条件が合わないとき

- `nixos.*` や `account.*` の要求、または別ユーザーのホーム要求を含む規則を選ぶと、`plan.standalone` が評価の段階で止めます（`has requirements outside home-manager.users.<名前>`）。
- 同じユーザーのホームを NixOS 側がすでに管理している場合は、適用時に `the NixOS configuration of this host already manages the home` で止まります。
- 所有者の値や他ホスト情報を読む規則（`git_identity` など）は、`owner` や `machines` がないというエラーになります。

## 管理者権限

[hosts/purposes.dsl](../../hosts/purposes.dsl) で、その人に付与する権限を選びます。実際の権限は、他の規則や NixOS モジュールの設定も合わせて決まります。

| 規則 | 権限 |
|---|---|
| `system_administration(m, u)` | `wheel` グループに入り、`sudo` を使える |
| `passwordless_rebuild(m, u)` | `/run/current-system/sw/bin/nixos-rebuild` をパスワードなしの `sudo` で実行できる。`system_administration(m, u)` を含む |

`passwordless_rebuild` は、実質的に root 権限を渡します（[理由](../architecture/users.md#nixos-rebuild-の-nopasswd)）。管理者として信頼できる人にだけ選びます。

選べるのは、構成を編集して NixOS を適用できる管理者です。`home_manager = false` の人が自分の flake で選んでも、権限は増えません。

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
- [NixOS-WSL の既定ユーザー](../architecture/wsl.md) は、利用目的を空にしても `wheel` と `trusted-users` に残ります。
