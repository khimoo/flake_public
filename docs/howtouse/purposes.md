# DSL から NixOS モジュールを作る

このリポジトリは [purposes](https://github.com/khimoo/purposes) を使います。既存ホストに目的を追加する手順は[利用目的ごとの設定](./purpose-config.md)を参照してください。

## 単独で使う

別の flake から使う場合は `inputs.purposes.url = "github:khimoo/purposes";` を追加します。次の内容で flake と同じディレクトリに `standalone.dsl` を作ります。

```text
development <= { pkgs.git in environment.systemPackages }
```

NixOS モジュールから次のように使います。

```nix
let
  plan = inputs.purposes.lib.compile {
    inherit pkgs;
    props = [ ./standalone.dsl ];
    purposes = [ "development" ];
  };
in {
  imports = [ plan.module ];
}
```

`pkgs` には評価時にコンパイラを実行する環境のパッケージ集合を渡します。外部の前提条件は `plan.assumptions` に残ります。
