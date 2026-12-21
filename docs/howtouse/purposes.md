# DSL から NixOS モジュールを作る

このリポジトリは [purposes](https://github.com/khimoo/purposes) を使います。既存ホストに目的を追加する手順は[利用目的ごとの設定](./purpose-config.md)、このリポジトリの規則を自分のホームで使う手順は[自分の flake でホームを管理する](./users.md#自分の-flake-でホームを管理する)を参照してください。

## 単独で使う

別の flake から使う場合は `inputs.purposes.url = "github:khimoo/purposes";` を追加します。次の内容で flake と同じディレクトリに `standalone.dsl` を作ります。

```text
development(m) <= { pkgs.git in nixos.environment.systemPackages(m) }

select { development(desktop) }
```

`nixosSystem` を呼ぶ場所で、次のように使います。

```nix
let
  system = "x86_64-linux";
  plan = (inputs.purposes.lib.forSystem system).compile {
    from = [ ./standalone.dsl ];
  };
in
nixpkgs.lib.nixosSystem {
  inherit system;
  modules = [ ./configuration.nix (plan.nixos "desktop") ];
}
```

- `forSystem` には、コンパイラを実行する機械の system を渡します。構成対象の system と違ってもかまいません。
- `from` には、DSL ファイルかディレクトリを並べます。`unsafe` が import するファイルも `from` に含めます。ディレクトリを指定すれば、中のファイルはすべて含まれます。
- `select { }` が空なら、どのマシンにも何も設定しません。

## 複数ホストとユーザーを扱う

複数のホストやユーザーがいる構成でも、同じ `compile` を 1 回呼び、マシン名ごとに `plan.nixos <マシン名>`（または単独ホーム向けの `plan.standalone <マシン名> <ユーザー名>`）を取り出します。

```text
server(m) <= { nixos.services.openssh.enable(m) = true }
development(m, u) <= {
  pkgs.git in home.home.packages(m, u)
  "audio" in account.extraGroups(m, u)
  u in nixos.nix.settings.trusted-users(m)
}

select {
  server(desktop)
  development(desktop, alice)
}
```

```nix
plan = (inputs.purposes.lib.forSystem system).compile {
  from = [ ./standalone.dsl ];
  facts = {
    address.desktop = "desktop.example";
  };
};
```

- `nixos.<option>(m)` はマシン `m` の NixOS option、`account.<option>(m, u)` は `users.users.<u>.<option>`、`home.<option>(m, u)` は `home-manager.users.<u>.<option>` に対応します。
- `facts` を使うと、Nix 側で持っている値を DSL の事実として渡せます。
- `home.*` を使うには、Home Manager の NixOS モジュールも `modules` に加えます。このリポジトリでの使い方は [configurations.nix](../../lib/configurations.nix) にあります。
