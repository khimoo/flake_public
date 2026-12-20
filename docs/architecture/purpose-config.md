# 利用目的から設定を決める仕組み

[利用目的を変更する](../howtouse/purpose-config.md) · [ホストとユーザーの境界](configuration.md)

[ホストの宣言](../../hosts/) は、ホスト全体の利用目的と各ユーザーの利用目的を選ぶ。[lib/configurations.nix](../../lib/configurations.nix) は宣言を正規化し、選択と適用先の組を [purposes](https://github.com/khimoo/purposes) に渡す。purposes は十分条件をたどり、要求を適用先の具体的な option に置き換えて、一つのモジュールにまとめる。設定値の合成には NixOS と Home Manager のモジュールを使う。

## 選択と適用範囲

ホストの宣言は、通常の attribute set である。

```nix
{
  from = [ ../../props ];
  purposes = [ "personal_pc" ];
  users.pomu = {
    purposes = [
      "system_administration"
      "programming"
    ];
  };
  # hostname、system、modules などが続く
}
```

`users` の名前がユーザー名になる。組み立ての内部では、名前を含むユーザーの一覧に変換してモジュールに渡す。

`from` の DSL ファイルは一つの名前空間を作る。フォルダの配置は選択に影響しない。

1. ホストの `purposes` と、ユーザーごとの `purposes` を、それぞれ `selections` の一項目にする。
2. 各項目に、DSL の `@` で始まる変数の値 `args` を付ける。
3. 全項目を一度に `(inputs.purposes.lib.forSystem executionSystem).compile { from; selections; }` へ渡す。purposes が変数を値に置き換え、要求を具体的なパスにしてから統合し、重複の除去と矛盾の検出を行う。`executionSystem` はコンパイラを実行する機械の system で、構成対象の system とは別に決まる。
4. 得られたモジュールを、`lib/configurations.nix` の組み立ての設定、ホストの宣言の `modules` と一緒に読み込む。

| 変数 | 値 | 使える選択 |
|---|---|---|
| `@system` | NixOS の option の根を指すパス（`{ path = [ ]; }`） | ホスト、ユーザー |
| `@account` | パス `users.users.<名前>` | ユーザー |
| `@hm` | パス `home-manager.users.<名前>` | ホームを管理するユーザー |
| `@user` | ユーザー名の文字列 | ユーザー |

たとえば `pomu` が選んだ規則の `@account.extraGroups` は `users.users.pomu.extraGroups` になり、`@system.wsl.defaultUser = @user` は `wsl.defaultUser = "pomu"` になる。`@` のないパスは変数を含まない具体的なパスとして扱う。このリポジトリの規則は、適用先が読めるように、どの option も変数から書き始める。

`@` の付いた変数は、規則の引数に宣言しない。purposes が、右辺とそこからたどる規則に現れる変数を集め、その選択の `args` から値を取る。`locale(name)` の `name` のような通常の引数は、これまでどおり呼び出す側が値を渡す。適用先とユーザー名はどの規則でも選んだ人だけで決まるので、規則から規則へ手で渡す引数にしない。

ホストの選択は `@system` しか持たないので、`@account`、`@hm`、`@user` を必要とする規則をホストの `purposes` に書くと評価が止まる。誰のアカウントやホームに入れるのかが決まらないためである。このため `personal_pc` の右辺にはシステム側の規則だけを挙げ、ホームに入るものは使う人が選ぶ。

個人用 PC では、ユーザーが `personal_desktop` を選ぶと GUI、日本語入力、デスクトップ環境と Twindesk が入る。ホストの `personal_pc` とユーザー側の `desktop` は、ログイン画面などの共通設定を `desktop_system` から一度だけ取り込む。

二人が同じ端末を必要としても、各人のフォントの要求は独立している。二人がシステム全体の同じ option に異なる値を要求すれば、ホストの構成を作れない。ユーザーが選んだ規則の `@system.` の要求は、全員が使うシステムに入る。

## コンパイラの実行環境

通常の `nixosConfigurations` と `homeConfigurations` は各ホスト自身で更新できるように、対象の system と同じプラットフォームでコンパイラを動かす。別の環境から構成を評価する場合は、`lib.configurationsFor` にコンパイラを実行する system を渡す。診断 CLI もこの方法を使う。

```sh
nix eval --raw .#lib.configurationsFor --apply 'f: (f "x86_64-linux").nixosConfigurations.nixos-oci.config.system.build.toplevel.drvPath'
```

この例で得られるのは aarch64-linux の構成である。実際にそのシステムをビルドするには、対象のパッケージをキャッシュから取得するか、ビルドできる環境が要る。

## 手書きのモジュールの適用先

`unsafe` のコードブロックには、モジュールになる Nix の式を書く。適用先は `unsafe` の前のパスだけで決まり、ファイル名からは判定しない。`.nixos.nix`、`.home.nix`、`.user.nix` は、中身を読む人に用途を伝える名前にすぎない。モジュールの引数も通常の NixOS と Home Manager のものを使う。

選んだ人ごとに違うシステム設定は、グループへの所属のように単純なら、DSL に `@account.extraGroups` の要求を直接書く。ユーザー名を option の値にするだけなら、`@user in @system.nix.settings.trusted-users` のように書く。どちらにも収まらない設定（その人のホームを指すマウントや systemd のユニットなど）は、`@system.unsafe(@user)` でユーザー名をモジュールに渡す。コードブロックの式は、括弧の中の値を順に受け取ってモジュールを返す関数になる。

```nix
# import ./example.user.nix の中身
name:
{ lib, host, ... }:
{
  # この規則を選んだ人（name）の設定
}
```

Nix に渡るのは、括弧に書いた引数だけである。purposes はコードブロックの文字を書き換えないので、中に `@user` や規則の引数を書いても値にならない。どの値に依存するかは、DSL の一行で読める。

ブロックは、書かれた場所、適用先、引数の組で見分ける。二人が `@system.unsafe(@user)` の規則を選ぶと、適用先は同じでも名前が違うので、二人分の設定が入る。引数のない `@system.unsafe` は、何人が選んでも一度だけ入る。

### `from` が読む範囲

`unsafe` の式が相対パスで読むファイルは、すべて `from` に含まれていなければならない。purposes は `from` のソースツリーごとに、相対位置を保ったまま Nix store に展開し、そこで式を評価する。`from` にないファイルは展開されないので、checkout に存在していても読めない。DSL ファイルを単独で指定したときは、そのファイルが import する `.nix` も指定する。

ホストの宣言に書く `from` は [props/](../../props/) だけでよい。`props/` の外にある `projects/`、暗号化済みファイルの `secrets/`、キャッシュ配布のスクリプト（`scripts/ci/`）は、このリポジトリの組み立てが明示して加える。展開したツリーと生成した Nix は store にだけあり、リポジトリにはコミットしない。

## 利用目的とホストのモジュールの分担

設定は、次の三か所のどれかに置く。

| 置き場所 | 置くもの |
|---|---|
| `hosts/<ホスト>/default.nix` の値 | 宣言の値（`system`、`state_version`、`users`、パスワードハッシュ、`home_manager` など）と、`purposes` の選択 |
| `hosts/<ホスト>/hardware.nix` | 機械と platform に固有の設定。生成済みのハードウェア設定、ブートローダー、カーネルやスワップの調整、NixOS-WSL や OCI のモジュール |
| `lib/configurations.nix` | 構成を組み立てるのに要る設定。ホスト名、アカウントの作成、Home Manager の統合、flake の有効化、起動順序の検査 |

ホストの `modules` は `[ ./hardware.nix ]` とし、会社 PC だけは[隔離の検査](../../hosts/nixos-work-wsl/isolation.nix)も挙げる。この検査は、利用目的を足した結果を調べるものなので、選択で外せる場所に置かない。アカウントの有無は、誰かが利用目的を選んだかどうかに左右されない。

残りの運用と権限は、全ホストで選ぶものでも規則にする。どのホストに何が入り、誰が管理者なのかが、宣言の `purposes` だけで読める。機械全体のもの（`personal_pc`、`japanese_environment`、`maintain_nix_store` など）はホストの `purposes` に、特定の人のアカウントかホームに関わるもの（`system_administration`、個人フォルダ、常設のリモートビルドなど）はその人の `purposes` に書く。代償として、新しいホストでは必要な規則を自分で挙げる。`system_administration` などを選び忘れても、評価は止まらない。

ホストの `modules` は、規則が選ばれたときだけ宣言される option（`local.keyd` など）に値を入れない。入れると、その利用目的を外しただけで評価が止まる。

規則は、GPU、KVM、センサーのような実機の条件を持たない。評価からは実機が見えないので、DSL に条件を書いても、人が書いた別の宣言と照らし合わせるだけになる。その機械で動く利用目的を選ぶのは、ホストの宣言を書く人の責任とする。具体的な入力は、使う場所で確かめる。たとえば `host.data_device` がなければマウントの評価が止まり、対象外の system のパッケージは nixpkgs が拒む。書き込み先を間違えると取り返しのつかない処理は、[実行時に確かめる](minecraft-backup.md#マウントを確かめてからリポジトリを使う)。

入れる先のない設定は捨てずに止める。`home_manager = false` のユーザーが `@hm` を使う規則を選ぶと、評価が止まる。Home Manager だけの構成が NixOS の設定を求めたときの扱いは、次の節で説明する。

## ホームだけの構成と NixOS の約束

Home Manager だけで適用する構成は二つある。`kind = "home"` のホストと、ユーザーが自分の flake で `lib.homeConfiguration` から作るホームである。どちらも同じ処理を通り、一つのホームにつき一人のユーザーを持つ。後者は、このリポジトリのホスト、ユーザー、持ち主の値を読まない。

この構成でも、選択には NixOS ホストのユーザーと同じ四つの変数を使う。加えて `localRoot` に `@hm` のパスを渡し、具体的なパスがその下にある要求だけを自分のホームに対応付ける。要求は三つに分かれる。

- `@hm.` の要求と `@hm.unsafe` は、`home-manager.users.<名前>` を取り除き、自分の Home Manager に入れる。
- `@system.` と `@account.` の要求は、自分では満たせない外部の要求になる。`programs.nix-ld.enable` のような具体的なパスで、ホストが公開した約束に含まれるかを、activation が `writeBoundary` の前に確かめる。外部の要求がなければ、約束のファイルは読まない。
- `@system.unsafe` と `@account.unsafe` は、何を設定するかが要求として書かれていないので比べられない。評価を止める。

確かめる時点を activation にするのは、評価の結果を実機の状態に依存させないためだ。同じ flake はどこで評価しても同じ世代になり、その世代を適用する機械で条件を確かめる。

### 何を公開するか

NixOS ホストは `/etc/purposes/requirements.json` に約束を書く。対象は次の条件をすべて満たすものだけである。

- 選ばれた規則が、DSL の要求として書いている。
- [公開する option の一覧](../../lib/configurations.nix)に、具体的なパスがある。
- 真偽値、整数、文字列か、それらのリストである。

要求はマージ後の値に対する assertion も通るので、適用できた世代では約束と設定値が一致する。一覧にない要求、`unsafe` のモジュールが設定した値、既定値、ユーザーの情報は出さない。ファイルはホストの全ユーザーが読めるので、一覧には公開してよい option だけを足す。

ファイルがないこと（確認できない）と、ファイルに option がないこと（未確認）は違う。どちらの場合も、その設定が実際に無効だとは言えない。ホストの `modules` が直接 nix-ld を有効にしていても、規則が要求していなければ未確認になる。約束にない条件を推測で通さず、どちらも適用を止める。

### Galois 接続で見る

purposes は、規則の選択 S から要求 F(S) を求める操作と、要求 R のもとで成り立つ規則の集まり G(R) を求める操作を、次の関係で結ぶ。

```text
F(S) ≤ R  ⇔  S ⊆ G(R)
```

一つの構成を作るときは左から右へ使う。S を選び、F(S) をすべて設定に入れる。ホームだけの構成では、F(S) のうち自分のホームの部分を設定に入れるので、残るのは外部の部分が、ホストの約束 R に含まれるかどうかである。たとえば `use_uv` を選ぶと、残る要求は `programs.nix-ld.enable = true` になる。R がこれを含むことは、R と自分のホームの設定を合わせたもとで `use_uv` が成り立つことと同じ意味になる。そのため、ホストは誰がどの規則を使うかを知らずに約束を公開でき、ホームはホストの選択を知らずに確かめられる。両者が共有するのは要求だけである。

規則の定義を固定すると、選択 S を増やしても F(S) は減らない。同じホームの要求を比べる限り、既存の約束をすべて含むように R を増やしても照合は通る。以前の約束が失われると、次の適用で止まることがある。

この関係が扱うのは宣言した option の値までである。nix-ld が有効という約束は、uv の取得した Python が必要とするライブラリがそろっていることや、起動することまでは示さない。`unsafe` の中身も比べない。確かめるのは適用するときだけなので、その後に NixOS の世代が変わっても、適用済みのホームには反映されない。

## 値の共有

複数の規則が同じ設定を必要とするときは、共通の規則を右辺に挙げる。実装の共有には Nix の関数や相対パスの import を使う。複数のモジュールから設定を集める場合は、受け取る機能が option を宣言する。たとえば [Neovim](../../props/editor/neovim/neovim.home.nix) が宣言した `local.neovim` に [RustOwl](../../props/editor/neovim/nvim_rustowl.home.nix) が設定を追加する。

共通の引数には `host`、全ホストの値 `machines`、持ち主の値 `owner`、ホストとユーザーごとの選択名 `selections` がある。[自宅サーバーの解決](../../props/network/find_home_server.nix) では、サービスを提供するホストを選択名から探す。共有引数へのアクセスは隔離されない。ユーザー固有の情報をどこに出力するかは、モジュールのレビューと[分離の検査](../../tests/invariants.nix)で確かめる。

## 保証の範囲

DSL の等号はマージ後の値との一致を、所属はリストに指定した要素が含まれることを要求する。purposes が生成する assertion は、手書きのモジュールが `mkForce` で要求を破った場合にも、構成の assertion を検査する段階で失敗する。個別の option の評価だけでは assertion が評価されない場合がある。

`unsafe` は通常のモジュールを読み込む。モジュールは `config` を読み、条件分岐や追加の import を使える。その内部の依存がすべて DSL に表れる保証はない。選択されなかった規則からは設定を出さないが、別のモジュールが同じ設定を出すことはある。宣言していない値が既定のままであること、選んだ機能が実機で動くこと、スクリプトが意図どおり動くことは別に確かめる。

## 変更が影響する範囲

[診断コマンド](../../scripts/purposes-cli/) はコンパイル結果を読み、選択理由を表示するために依存関係をたどる。描画や最短経路の計算は switch に不要なので、診断時だけ実行する。評価したホストで使われていない規則はこの一覧に現れない。ファイル参照の推定は動的なパスや設定値を介した依存を取りこぼし得るため、検証範囲は[検証ガイド](../howtouse/validation.md)に従って決める。
