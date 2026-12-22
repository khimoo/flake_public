# ユーザー管理

設計方針については [ユーザー管理](../architecture/users.md) を参照してください。

## ユーザーの追加

ユーザーを追加するには、`hosts/<ホスト>/default.nix` の `users.users.<ユーザー名>` にアカウントを追加し、[hosts/purposes.dsl](../../hosts/purposes.dsl) の `select { ... }` にそのユーザーの利用目的を書きます。アカウントは、利用目的を何も選ばなくても作られます。

リポジトリ所有者の設定（Git identity、エージェント設定、秘密情報の配置先など）は [owner.nix](../../hosts/owner.nix) で管理されており、対応する規則（`git_identity`、`agent_config`、`personal_files` など）を選んだユーザーにのみ反映されます。`git_identity` は選んだ人の Git に所有者の名前とメールを設定するので、所有者以外は選びません。

```nix
# hosts/<ホスト>/default.nix
users.users.alice = {
  isNormalUser = true;
  initialHashedPassword = "$6$...";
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
| このリポジトリ | ホストのファイルの `home-manager.users.<名前>` に挙げる | 管理者が NixOS と一緒に `nixos-rebuild switch` |
| 本人の flake | `home-manager.users` に挙げず、[本人の設定](#自分の-flake-でホームを管理する)で standalone ホームを作る | 本人が `home-manager switch`。NixOS の再構築は不要 |
| 管理しない | `home-manager.users` に挙げず、ホームを構成する規則も選ばない | 本人がファイルを直接編集 |

後の2つは、このリポジトリから見ると同じ宣言です。OS アカウントと、DSL で選んだシステム側の設定だけが入ります。Niri やランチャーのようにシステム全体の既定値がある機能は、どの場合も使えます。

`nixos-desktop` の `mase` は管理しません。ホームは本人が編集し、[hosts/nixos-desktop/default.nix](../../hosts/nixos-desktop/default.nix) の assertion（`!(config.home-manager.users ? mase)`）が、選ばれた規則による mase のホームの構成を評価時に止めます。`hosts/purposes.dsl` からは `personal_folders(nixos-desktop, mase)` と `network_manager_access(nixos-desktop, mase)` を選んでいます。`personal_folders` は、データ用ディスクのフォルダをホームにマウントするシステム側の設定なので、Home Manager がなくても働きます。

```nix
# hosts/nixos-desktop/default.nix
users.users.mase = {
  isNormalUser = true;
  initialHashedPassword = "$6$...";
};
```

このユーザーに対してホームの設定（`home.*` の要求か `home.unsafe`）を求める規則を選ぶと、ほかの規則を経由する場合も含めて assertion が評価を止めます。入れる先がない設定を黙って捨てないためです。

### パラメータ一覧

ユーザー名は `users.users.<ユーザー名>` の名前で決まります。項目の中には次の値を書きます。

| キー | 必須/既定値 | 説明 |
|---|---|---|
| `isNormalUser` | 未指定 | 普通のログインアカウントにする |
| `description` | 未指定 | 表示名 |
| `initialHashedPassword` | 未指定 | 初回ログイン用パスワードハッシュ |
| `hashedPassword` | 未指定 | rebuild ごとに強制適用されるパスワードハッシュ |

グループと権限の項目はありません。グループに入れるには、`account.extraGroups(m, u)` を要求する規則を選びます（[書き方](purpose-config.md#十分条件を編集する)）。

パスワードハッシュは `mkpasswd -m sha-512` コマンドで生成できます。`initialHashedPassword` を使用した場合、初回ログイン後に `passwd` コマンドで変更可能です。

## 個人の設定と機能の選択

規則が読むユーザーごとの値は、ホストのファイルの該当ユーザーの項目に記述します。他ユーザーの設定は引き継がれません。チェックアウトの既定位置は `<ホーム>/sagyo/flake_public`（[props/editor/checkout.nix](../../props/editor/checkout.nix)）です。

```nix
# hosts/<ホスト>/default.nix（nixos-desktop の例）
home-manager.users.pomu.local.personalFiles.repos = [
  {
    url = "git@github.com:khimoo/llm-wikis.git";
    dest = "sagyo/llm-wikis";
  }
];
```

所有者以外の Git の名前とメールは、ユーザーの項目に書いても反映されません。ホームをこのリポジトリで管理する人の分は、ホストのファイルに Home Manager の設定として書きます。本人の flake で管理する人は、次の例のように自分の `home.nix` に書きます。

```nix
# hosts/<ホスト>/default.nix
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

ホームを自分のリポジトリで管理しながら、このリポジトリのホーム向け規則（`shell`、`git`、`dev_tools` など `home.*` のみを使う規則）を使えます。

### 1. 自分のリポジトリを作る

flake は全 NixOS ホストで有効です。`~/home-config` に次の3つのファイルを置きます。

`flake.nix`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    purposes = {
      url = "github:khimoo/purposes";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake_public.url = "github:khimoo/flake_public";
  };

  outputs = { nixpkgs, home-manager, purposes, flake_public, ... }:
    let
      system = "x86_64-linux";
      # このリポジトリの規則（props/）と自分の規則を同じ名前でコンパイルする。
      plan = (purposes.lib.forSystem system).compile {
        from = [ "${flake_public}/props" ./mine.dsl ];
      };
    in {
      homeConfigurations.mase = home-manager.lib.homeManagerConfiguration {
        pkgs = nixpkgs.legacyPackages.${system};
        modules = [
          (plan.standalone "local" "mase")
          ./home.nix
        ];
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
  # standalone ホームには OS のアカウントから名前導出できないので、自分で書く。
  home.username = "mase";
  home.homeDirectory = "/home/mase";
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
| `system` | ホームを使う機械の system。コンパイラとパッケージはこの system で評価する |
| `from` | 規則と選択の source。このリポジトリの規則を使うなら `"${flake_public}/props"` と自分の DSL ファイルを並べる。`unsafe` が import するファイルも、ここに並べるか、指定したディレクトリの中に置く。両者は一つの名前空間になり、同じ名前を定義するとエラー |
| `facts` | DSL に渡す追加の事実（文字列・整数・真偽値の入れ子。省略可）。DSL ファイルとして `from` に並べてもよい |
| `modules` | 通常の Home Manager モジュール。`plan.standalone <マシン名> <ユーザー名>` のマシン名とユーザー名は `select` で使う名前と揃える |

macOS のホームでは `home.homeDirectory` を `/Users/<名前>` にします。評価の例は [tests/configurations.nix](../../tests/configurations.nix) の `mkDarwinHome` にあります。

### 2. 確かめてから適用する

```sh
cd ~/home-config
home-manager switch -n --flake . && home-manager switch --flake .
```

以後は自分のファイルを編集して `home-manager switch --flake .` を実行します。管理者の作業も NixOS の再構築も要りません。規則とパッケージは `nix flake update flake_public` を実行したときに新しくなります。

### 条件が合わないとき

- `nixos.*` や `account.*` の要求、または別ユーザーのホーム要求を含む規則を選ぶと、`plan.standalone` が評価の段階で止めます（`has requirements outside home-manager.users.<名前>`）。
- 持ち主の値を読む規則（`git_identity` など）は `local.owner` option を読みます。自分の flake が [hosts/owner-options.nix](../../hosts/owner-options.nix) を import しない、または `local.owner` を与えない場合、その規則を選ぶと評価が止まります。このリポジトリの持ち主の値は、自分のホームには必要ありません。
- 機械ごとの事実（`data_device` など）を要求する規則は、その事実を `from` の source か `facts` に定義しないと同じく評価が止まります。
- 同じホームを NixOS 側と standalone の Home Manager の両方で管理しないでください。このリポジトリは競合を自動では検出しません。

## 管理者権限

[hosts/purposes.dsl](../../hosts/purposes.dsl) で、その人に付与する権限を選びます。実際の権限は、他の規則や NixOS モジュールの設定も合わせて決まります。

| 規則 | 権限 |
|---|---|
| `system_administration(m, u)` | `wheel` グループに入り、`sudo` を使える |
| `passwordless_rebuild(m, u)` | `/run/current-system/sw/bin/nixos-rebuild` をパスワードなしの `sudo` で実行できる。`system_administration(m, u)` を含む |

`passwordless_rebuild` は、実質的に root 権限を渡します（[理由](../architecture/users.md#nixos-rebuild-の-nopasswd)）。管理者として信頼できる人にだけ選びます。

選べるのは、構成を編集して NixOS を適用できる管理者です。OS アカウントを管理しない人が自分の flake で選んでも、権限は増えません。`system_administration` と `passwordless_rebuild` は `account.*` の要求を含むため、`plan.standalone` が評価の段階で止めます。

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
