# DSL から NixOS モジュールを作る

このリポジトリは [purposes](https://github.com/khimoo/purposes) を使います。既存ホストに目的を追加する手順は[利用目的ごとの設定](./purpose-config.md)、このリポジトリの規則を自分のホームで使う手順は[自分の flake でホームを管理する](./users.md#自分の-flake-でホームを管理する)を参照してください。

## 単独で使う

別の flake から使う場合は `inputs.purposes.url = "github:khimoo/purposes";` を追加します。次の内容で flake と同じディレクトリに `standalone.dsl` を作ります。

```text
development <= { pkgs.git in environment.systemPackages }
```

`nixosSystem` を呼ぶ場所で、次のように使います。

```nix
let
  system = "x86_64-linux";
  plan = (inputs.purposes.lib.forSystem system).compile {
    from = [ ./standalone.dsl ];
    select = [ "development" ];
  };
in
nixpkgs.lib.nixosSystem {
  inherit system;
  modules = [ ./configuration.nix plan.module ];
}
```

- `forSystem` には、コンパイラを実行する機械の system を渡します。構成対象の system と違ってもかまいません。
- `from` には、DSL ファイルかディレクトリを並べます。`unsafe` が import するファイルも `from` に含めます。ディレクトリを指定すれば、中のファイルはすべて含まれます。
- `select = [ ];` なら、何も設定しません。

## 適用先を分ける

複数のユーザーがいる構成では、`select` の代わりに `selections` を渡します。`prefixes` は、DSL で使う接頭辞と実際の option の対応です。`standalone.dsl` を、接頭辞を使う規則に変えます。

```text
server <= { system.services.openssh.enable = true }
development <= { pkgs.git in hm.home.packages, "audio" in account.extraGroups }
```

```nix
plan = (inputs.purposes.lib.forSystem system).compile {
  from = [ ./standalone.dsl ];
  selections = [
    {
      select = [ "server" ];
      prefixes.system = [ ];
    }
    {
      select = [ "development" ];
      prefixes = {
        system = [ ];
        account = [ "users" "users" "alice" ];
        hm = [ "home-manager" "users" "alice" ];
      };
    }
  ];
};
```

`hm` を使うには、Home Manager の NixOS モジュールも `modules` に加えます。`prefixes` にない接頭辞を使う規則を選ぶと、評価が止まります。このリポジトリでの使い方は [configurations.nix](../../lib/configurations.nix) にあります。
