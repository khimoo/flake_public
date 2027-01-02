# flake_public

自分の PC やサーバーを何に使うのか、ある設定がなぜそこにあるのかを、後からたどれるようにするための NixOS と Home Manager の構成です。

[使い方](docs/howtouse/README.md) · [セットアップ・適用](#セットアップ適用) · [設計判断](docs/architecture/README.md) · [AI 作業規約](AGENTS.md)

## 基本方針

### バックアップをやめたら、何を消してよいか

たとえば、あるサーバーでバックアップをやめるとします。タイマーは消せそうです。では、データベースや転送用のコマンドも消してよいでしょうか。設定を追加したときの経緯を覚えていても、今は別の用途でも使っているかもしれません。

そこで、[利用目的の選択](hosts/purposes.dsl)には全ホストと各ユーザーの利用目的・サービスの所在を、[props/](props/) にはその目的を実現するのに十分だと考える条件を書きます。[xsaved の定義](props/xsaved/xsaved.dsl)には次の規則があります。

````text
xsaved_backup(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./xsaved_backup.home.nix
  ```,
  failure_notify(m, u),
  secrets(m, u),
  serve_xsaved(m, u)
}
xsaved_web_resident(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./xsaved_web_resident.home.nix
  ```,
  failure_notify(m, u),
  serve_xsaved(m, u)
}
````

右辺の条件がすべてそろえば、左辺の命題を満たすと考えます。構成を作るときは逆向きに、選んだ目的から右辺をたどります。この展開を [purposes](https://github.com/khimoo/purposes) が担当します。

`xsaved_backup(nixos-oci, pomu)` を選択から外しても、`xsaved_web_resident(nixos-oci, pomu)` やクライアントの `use_xsaved` から `serve_xsaved(nixos-oci, pomu)` にたどり着けます。したがって、`serve_xsaved` が要求する PostgreSQL と rsync は残ります。逆に、どの目的からも必要とされなくなった設定は、この経路からは構成に入りません。すでに保存したデータを消してよいかは別の判断です。

ある設定がなぜあるのか、目的を外すと何が消えて何が残るのかには、`purposes why` と `purposes remove` が規則から直接答えます（[利用目的の根拠を調べる](docs/howtouse/purpose-config.md#利用目的の根拠を調べる)）。

### 何を保証できるか

「SSH が使えれば開発できる」と宣言する人も、エディタやコンパイラまで手元に必要な人もいます。どこまでそろえば目的を達成できるかは、定義を書く人が決めます。

purposes は宣言された要求を集め、矛盾を検出します。たとえば `nixos.services.postgresql.enable(m) = true` と書けば、ほかのモジュールをマージした後もその値が成り立つかを assertion で検査します。成り立たなければ評価が止まり、どの規則の要求が破られたかをメッセージで示します。Nix と固定した入力は同じ構成を再現するための土台になります。それだけで PostgreSQL が実機で起動し、バックアップから復元できるとは言えません。

`home.unsafe(m, u)` のコードブロックは、宣言だけでは扱えない処理を手書きの Nix に任せる箇所です。どの目的がそのモジュールを必要とするかは追えます。スクリプトの動作や、宣言していないオプションが既定値のままかどうかは、DSL の保証範囲に含まれません。

### どこまでをこのリポジトリで作るか

ここで決めたいのは、どのソフトウェアを選び、どう設定し、どう組み合わせて使うかです。たとえば、GPU を使う複数の処理をどのマシンで順番に動かすかは、この環境の都合です。ジョブを受け付けて順番に実行する GPU Queue は、別の環境でも使えるプログラムです。命題の依存関係を展開する仕組みは、ほかの構成でも使えるよう purposes に集約していきます。

依存の向きは一方向に保ちます。flake_public が GPU Queue や purposes を使います。どちらも、このリポジトリの配置や私のホスト名を知る必要はありません。

#### 自作ソフトウェアはいつ独立させるか

[GPU Queue](projects/gpu-queue/)、[AIboard](projects/aiboard/)、[PLaMo Translate](projects/plamo-translate/)、[Tailnet Gate](projects/tailnet-gate/) のように単独で使えるものは、いずれ公開リポジトリに切り出せる形で育てます。最初から別リポジトリに分けると、まだ頻繁に変わるインターフェースを試すたびに、公開と利用側の更新が必要になります。

まずは同じリポジトリの `projects/` 配下で、各プロジェクトの実装、使い方、テストをまとめる方針です。そのディレクトリだけを取り出してもビルドとテストができ、保存先や接続先は外から渡せるようにします。公開してからは flake input の参照先を切り替えます。Python のパッケージとして完結するものに、独立のためだけに flake を追加する必要はありません。

#### fork を作ったら、いつまで保守するか

Niri の独自のオーバーレイ機能のように、上流とは異なる使い方を今後も維持したい場合は、自分の fork を継続して使います。一方、pstack-t3 のスキルをどのディレクトリに配置するかは、この環境の設定で決められます。配置を変えるだけなら上流をそのまま使えます。

Kitty が Wayland の IME にカーソル前後の文字を渡す処理や、Tinymist が SSHFS 上のファイル変更を検出する処理は、ほかの利用者にも役立ちます。こうした変更は上流への提案を優先します。修正を試すために fork を作っても、修正を含む版を採用できれば、こちらのパッチや入力の差し替えは外せます。

MyPaint や Anki のようにビルド環境との組み合わせで問題が出る場合は、アプリケーションと nixpkgs のどちらで直すのが適切かを切り分けます。[一時的な overlay](overlays/temporary-patches.nix) には、何が起きるのか、どの条件で外せるのかを残します。fork を使う場合も、ソースを差し替えるだけで済むなら nixpkgs のパッケージ定義を再利用します。

### 命題を分ける粒度と、ファイルをまとめる粒度

Niri の利用と画面の自動回転を別々に選べるようにしても、両方の設定を調べる人にとっては同じディレクトリにある方が便利です。[Niri の規則](props/desktop/niri/) のように、関連する複数の命題をまとめて管理します。ディレクトリ名は命題の名前空間になりません。

同じディレクトリには、命題を実現するものも置きます。`unsafe` が import する入口の Nix ファイル、入口が読むスクリプト、設定ファイル、パッケージ定義、その機能だけのテストです。Niri なら、KDL の設定、自動回転のスクリプト、portal の設定と、それぞれのテストが [props/desktop/niri/](props/desktop/niri/) に並びます。機能を調べるときも外すときも、一つのディレクトリを見れば足ります。

`unsafe` は、構成に入る処理の入口だけを示します。適用先は `nixos.unsafe(m)`、`account.unsafe(m, u)`、`home.unsafe(m, u)` の先頭の名前と先頭の引数で決まります。選んだ人の名前や接続先サーバ名が要る入口には、`nixos.unsafe(m, u)` や `home.unsafe(m, u, service_host(xsaved))` のように余剰引数で渡します。`*.nixos.nix`、`*.home.nix`、`*.user.nix` という名前は中身を読む人に伝えるためのもので、適用先には影響しません。一つの規則で複数の入口を選べます。入口は補助のファイルを普通の Nix と同じく相対パスで読み、どの入口からも読まれないファイルは評価されません。そのため、テストを入口の隣に置けます。代わりに、`unsafe` に書き忘れた入口は評価を止めず、使われないままになります。入口を足したら、対象のホストを評価して確かめます。

二つの機能が同じフォント設定を要求するなら、共有する設定を一つの命題にできます。一方、二つのスクリプトが同じ JSON ライブラリを使う場合は、各プログラムのビルドや実行に必要な依存として管理できます。システムに何を設定するかを知るために、プログラム内部の依存をすべてたどる必要はありません。

### 何をテストとして残すか

設定を変えたときは、対象のホストを評価し、期待した変更が起きたかを確認します。DSL に書いた設定値をテストにも転記すると、設定を変えるたびに同じ判断を二か所に書くことになります。宣言自体を外してよいかは差分でレビューし、宣言どおりの値になったかは共通の検査に任せます。

恒久テストには、ほかの検査を通っても起こり得る不具合を検出する役割があります。たとえば、会社の PC に個人用の設定が入ることや、失敗した処理を再実行したときに既存のファイルを壊すことです。変更時だけの確認と、繰り返し実行するテストの区別は[検証ガイド](docs/howtouse/validation.md#恒久テストを残す条件)にまとめています。

## 構成

以下は現在の配置です。

| 配置 | 責務 |
|---|---|
| `flake.nix` | 構成・パッケージ・検証の入口 |
| [hosts/](hosts/) | 全ホスト・全ユーザーの利用目的と環境の事実を宣言する [purposes.dsl](hosts/purposes.dsl)、ホストごとの `default.nix`（ホスト固有の値・アカウント属性）と `hardware.nix` |
| [hosts/owner.nix](hosts/owner.nix) | Git identity、エージェント設定、秘密の配置先など、リポジトリの持ち主の値 |
| [props/](props/) | 機能ごとのディレクトリ。十分条件を書く DSL ファイル、規則が import する入口の Nix ファイル、入口が読むスクリプト・設定ファイル・パッケージ定義、その機能だけのテスト（`tests/`） |
| [lib/](lib/) | ホスト設定から使える補助モジュール（systemd の ordered start などの[NixOS ライブラリ](lib/systemd-ordering.nix)） |
| [projects/](projects/) | 単独で使える自作ソフトウェア。プロジェクトごとのディレクトリに実装、使い方、テストを置く |
| [overlays/](overlays/) | nixpkgs のパッケージの差し替えと互換性パッチ |
| [tests/](tests/) | 一つの機能に属さない検査（ユーザーの分離、不正な設定の拒否、文書、プロジェクトの組み合わせ）と、テストの共通部分 |
| [scripts/](scripts/) | リポジトリを扱うコマンド（検証）と CI |

[使い方](docs/howtouse/README.md) · [設計判断](docs/architecture/README.md) · [構成の境界](docs/architecture/configuration.md) · [AI作業規約](AGENTS.md)

## 対応範囲

- NixOS: `nixos-desktop`, `nixos-spin713`（x86_64 Linux）、`nixos-oci`（aarch64 Linux、Oracle Cloud 上の xsaved の DB・検索・バックアップ）。個人用 PC の土台はホストの利用目的 `personal_pc`、GUI と vault 同期はユーザーの利用目的（`gui`、`grow_notes` など）で選択。音楽制作はユーザーの利用目的 `make_music` で選択し、`nixos-desktop` だけで有効。GCE 上のオフロード先 VM `nixos-gce` は 2026-12 に撤去した（経緯は [設計判断](docs/architecture/gce-offload.md)、移設先は [xsaved の設計](docs/architecture/xsaved-oci.md)）。
- NixOS-WSL: `nixos-work-wsl`（x86_64 Linux、会社PC。GUI アプリは WSLg で表示）。持ち主の秘密・鍵・Git identity と自宅への接続経路が入る利用目的を選ぶと、[isolation.nix](hosts/nixos-work-wsl/isolation.nix) が評価を止める。[手順](docs/howtouse/wsl.md) · [設計判断](docs/architecture/wsl.md)
- Home Manager 単独: `pomu-macos`（aarch64 Darwin CLI）は今の `flake.nix` にはありません。自分の flake で `plan.standalone` と Home Manager を組み立てる書き方は[自分の flake でホームを管理する](docs/howtouse/users.md#自分の-flake-でホームを管理する)を参照してください。
- RustOwlの自動導入はx86_64 Linux限定。macOSのGUI・音楽制作・vaultプロファイルは未対応。
- macOS構成の評価と実機での適用は別の確認です。検証範囲は[検証ガイド](docs/howtouse/validation.md)を参照。

## セットアップ・適用

checkout の既定位置は `<ホーム>/sagyo/flake_public`。Neovim・Niri・Quickshell・kanshi・kitty の設定は既定で Nix store を使い、ライブ編集したいときだけ [Dev モード](docs/howtouse/dotfiles-mode.md) で checkout へ切り替えます。

初回に個人用の自動cloneを有効にする場合は、[SSH鍵とprivate repo](docs/howtouse/private-repo-clone.md) の前提を満たしてください。鍵配布を選択していないユーザーにはage鍵は不要です。

リポジトリで検証してから、ユーザー自身が適用します:

```sh
bash scripts/check.sh
sudo nixos-rebuild switch --flake .#nixos-desktop
```

別ディレクトリからは `--flake /絶対パス/flake_public#<構成名>` を使います。
NixOSで `etc_nixos_link` を選んだユーザーがいる場合、switch を実行すると、`/etc/nixos` が選んだユーザーのチェックアウト先へのシンボリックリンクに置き換わります。それ以降は、単に `sudo nixos-rebuild switch` を実行するだけで、ホスト名と同じ名前の構成が適用されるようになります（詳細は[仕組み](docs/architecture/configuration.md#etcnixos-のリンク)を参照）。
なお、その際にインストール時の `/etc/nixos` 内のファイルは削除されるため、必要なファイルがある場合はあらかじめリポジトリへ移動しておいてください。

## 新しいホストを追加する

1. `hosts/my-new-host/hardware.nix` に、対象機の生成済みハードウェア設定を置く。
2. `hosts/my-new-host/default.nix` に、ホストの値とアカウントを通常の NixOS モジュールとして書く:

   ```nix
   {
     imports = [ ./hardware.nix ];

     networking.hostName = "my-new-host";
     system.stateVersion = "26.05";

     users.users.alice = {
       isNormalUser = true;
       # mkpasswd -m sha-512 で作る。パスワードも鍵もないと、誰もログインできない。
       initialHashedPassword = "$6$...";
     };
   }
   ```
3. [hosts/facts.dsl](hosts/facts.dsl) に、ホストが動く system を追加する:

   ```text
   architecture(my-new-host) = "x86_64-linux"
   ```
4. [hosts/purposes.dsl](hosts/purposes.dsl) の `select { ... }` に、このホストとユーザーの利用目的を追加する:

   ```text
   select {
     base_nixos(my-new-host)
     network_manager(my-new-host)
     admin_user(my-new-host, alice)
     web_procedures(my-new-host, alice)
   }
   ```

`imports` には `hardware.nix` だけを挙げます（会社 PC は `isolation.nix` も）。[hosts/configurations.nix](hosts/configurations.nix) は、`hosts/` の下で `default.nix` を持つディレクトリをすべて `nixosConfigurations` に加えます。追加したファイルは、`git add` するまで flake から見えません。`architecture` の値は `base_nixos` が `nixpkgs.hostPlatform.system` に設定します。ホスト名とアカウントは [hosts/](hosts/) の各ホストのファイルにあり、flake の有効化と Home Manager の統合は [hosts/common.nix](hosts/common.nix) が全 NixOS ホストに入れます。時刻帯と言語、Nix store の手入れ、管理者の権限は自動では入らないので、上の例のように選びます（[共通の規則](docs/howtouse/purpose-config.md#運用と権限の規則)）。個人用 PC では、`network_manager` の代わりに `personal_pc(my-new-host)` を選ぶと音声や印刷などシステム側の土台が入り、ホームに入るデスクトップや日本語入力の設定はユーザー向けに選びます。機械で動かない利用目的（GPU、KVM、センサーが要るものなど）は評価で止まらないので、選ぶ人が確かめます（[分担](docs/architecture/purpose-config.md#利用目的とホストのモジュールの分担)）。

`system.stateVersion` は初回導入時の値を維持します。Home Manager の側にも `home-manager.users.<u>.home.stateVersion` があり、ホストのファイルで `lib.mkDefault` で設定します。マシン間 SSH に参加する場合は、[hosts/purposes.dsl](hosts/purposes.dsl) で接続元から接続先への `ssh_route(client, cu, server, su)` を選ぶか、各サービス利用規則（`use_xsaved`、`remote_build` など）を選びます。

NixOS ホストの利用者が自分のホームを別の flake で管理する場合は、[自分の flake でホームを管理する](docs/howtouse/users.md#自分の-flake-でホームを管理する)を参照してください。ホームだけの変更に NixOS の再構築は要りません。

持ち主の値は `hosts/owner.nix` に、ユーザーごとの値はホストのファイルのユーザーの項目に書きます。[ユーザー管理](docs/howtouse/users.md)と [利用目的ごとの設定](docs/howtouse/purpose-config.md)を参照してください。

複数ユーザー構成は [tests/default.nix](tests/default.nix) と [ハードウェア代替fixture](tests/fixtures/new-host.nix) で評価しています。fixture は実機へ適用する設定ではありません。
