# 利用目的から設定を決める仕組み

[利用目的を変更する](../howtouse/purpose-config.md) · [ホストとユーザーの境界](configuration.md)

[利用目的の選択と環境の事実](../../hosts/purposes.dsl)は、全ホストと各ユーザーの利用目的、および単一母艦サービスの所在を選ぶ。[flake.nix](../../flake.nix) は [props/](../../props/) と [hosts/purposes.dsl](../../hosts/purposes.dsl)、[hosts/facts.dsl](../../hosts/facts.dsl) を [purposes](https://github.com/khimoo/purposes) で一度にコンパイルし、[hosts/configurations.nix](../../hosts/configurations.nix) が各ホスト向けのモジュール（`plan.nixos <ホスト名>`）を NixOS 構成へ渡す。単独のホームには同じ plan の `plan.standalone` を使います（[ホームだけの構成](#ホームだけの構成)）。設定値の合成には NixOS と Home Manager のモジュールを使う。

## 選択と適用範囲

ホストごとの値（`networking.hostName`、`system.stateVersion`、`users.users` やデバイス固有の値など）は `hosts/<ホスト>/default.nix` に通常の NixOS モジュールとして書く。利用目的の選択は DSL の [hosts/purposes.dsl](../../hosts/purposes.dsl)、ホスト間の事実は [hosts/facts.dsl](../../hosts/facts.dsl) に書く。

```text
service_host(xsaved) = nixos-oci
service_user(xsaved) = pomu

select {
  base_nixos(nixos-desktop)
  personal_pc(nixos-desktop)
  admin_user(nixos-desktop, pomu)
  programming(nixos-desktop, pomu)
}
```

[props/](../../props/) と [hosts/purposes.dsl](../../hosts/purposes.dsl) の DSL ファイルはすべて一つの名前空間を作る。フォルダの配置は選択に影響しない。

1. `props/` の規則は、対象のマシン `m` やユーザー `u` を引数で受け取る。具体的なホスト名やユーザー名は書かない。
2. 要求の先頭（`nixos`・`home`・`account`）と先頭の引数で適用先が決まる。
3. 全ホストの DSL を、`inputs.purposes.lib.compile { from; }` へ一度に渡す。purposes が規則を展開し、ホストごとの具体的な Nix option に落として重複除去と矛盾検出を行う。ホストが動く system も規則で決まり、`base_nixos(m)` が事実 `architecture(m)` を `nixpkgs.hostPlatform.system` に要求する。
4. 得られた `plan.nixos <ホスト名>` を、[hosts/common.nix](../../hosts/common.nix) とホストの `default.nix` と一緒に `nixosConfigurations` へ読み込む。単独のホームは同じ plan の `plan.standalone <マシン名> <ユーザー名>` を Home Manager の構成へ渡す。

| 書き方 | 適用先 |
|---|---|
| `nixos.<option>(m)` | ホスト `m` の NixOS option `<option>` |
| `account.<option>(m, u)` | ホスト `m` の `users.users.<u>.<option>` |
| `home.<option>(m, u)` | ホスト `m` の `home-manager.users.<u>.<option>` |

たとえば `u in nixos.nix.settings.trusted-users(m)` はホスト `m` の `nix.settings.trusted-users` に `u` を追加し、`account.extraGroups(m, u) has "wheel"` は `users.users.<u>.extraGroups` に `"wheel"` を追加する。

複数ホストにまたがる規則も、同じ枠組みで書ける。たとえば `use_xsaved(m, u)` は事実 `service_host(xsaved)` と `service_user(xsaved)` を引き、クライアント `m` に手元の Caddy を置くと同時に、サーバ側へ `serve_xsaved`・SSH 経路・門番の許可端末リスト（`nixos.local.tailnet_gate.allow.xsaved(service_host(xsaved)) has m`）を要求する。

複数ホストで重複する大きなまとまり（全ホスト共通の `base_nixos(m)`、管理者共通の `admin_user(m, u)`、個人 PC 共通の `personal_workstation_user(m, u)`）は上位の規則として束ね、ホスト固有の選択は `select` に直接並べる。

二人が同じ端末を必要としても、各人のホームの要求は `home.*(m, u)` の引数 `u` で分離される。二人がシステム全体の同じ option に異なる値を要求すれば、ホストの構成を作れない。ユーザーが選んだ規則の `nixos.*(m)` の要求は、全員が使うシステムに入る。

## コンパイラの実行環境

purposes のコンパイラは Nix で書かれた関数で、評価中に何もビルドしません（IFD を使いません）。構成対象の system も受け取らないので、[flake.nix](../../flake.nix) は全ホストで 1 つの plan を使います。x86_64 の機械でも、エミュレーションなしで nixos-oci（aarch64-linux）の構成を評価できます。実際のビルドには、対象のパッケージをキャッシュから取得するか、ビルドできる環境が要ります。

```sh
nix eval --raw .#nixosConfigurations.nixos-oci.config.system.build.toplevel.drvPath
```

診断では、リポジトリの外から同じ source に対してコンパイルを呼び出します（[purposes の CLI での診断](../howtouse/purpose-config.md#利用目的の根拠を調べる)）。

## 要求と unsafe の分担

DSL の要求と `unsafe` は、意図して役割を分けている。DSL の要求には、ホストをまたぐ前提と、決まった値を入れる option を書く。要求は、マージ後の `config` が守る契約になる。purposes は要求どうしの矛盾を規則の名前と行で示し、`=`、`has`、`in` のどの要求にも assertion を付ける。ほかのモジュールや `lib.mkForce` が要求を破る値にすると、評価が止まる。assertion のメッセージには、option、満たされなかった演算、要求を宣言した規則とその `ファイル:行:列` が出る。

`unsafe` には、式で計算する値、スクリプト、生成するファイル、option の宣言を置き、通常の NixOS と Home Manager のモジュールに任せる。purposes は、どの選択がそのブロックを必要とするかを追う。ブロックの中だけで設定した値には assertion が付かないので、`lib.mkForce` などで変わっても評価は止まらない。

DSL は、除外、上書き、条件分岐を持たない。どれかを足すと、利用目的を一つ選んだだけで、ほかの利用目的の要求が消えることがある。今の DSL では、選択を足しても要求は消えず、両立しない要求は矛盾として評価を止める（[Galois 接続で見る](#galois-接続で見る)）。`unsafe` の処理を要求に移すために、DSL へ文字列の組み立てや条件を足さない。規則どうしの要求を比べられなくなるためである。

`local.niri_config` への寄与は、KDL の文をそのまま渡す生成ファイルの断片なので、`unsafe` に置く。

## 手書きのモジュールの適用先

`unsafe` のコードブロックには、モジュールになる Nix の式を書く。適用先は `nixos.unsafe(m, ...)`、`home.unsafe(m, u, ...)`、`account.unsafe(m, u, ...)` の先頭の名前と先頭引数だけで決まり、ファイル名からは判定しない。`.nixos.nix`、`.home.nix`、`.user.nix` は、中身を読む人に用途を伝える名前にすぎない。モジュールの引数も通常の NixOS と Home Manager のものを使う。

選んだ人ごとに違うシステム設定は、グループへの所属のように単純なら、DSL に `account.extraGroups(m, u)` の要求を直接書く。ユーザー名を option の値にするだけなら、`nixos.wsl.defaultUser(m) = u` のように書く。どちらにも収まらない設定（その人のホームを指すマウントや systemd のユニット、接続先サーバ名を受け取る設定など）は、`nixos.unsafe(m, u)` や `home.unsafe(m, u, service_host(xsaved))` のように、適用先を決める先頭引数の後ろへ値を並べて渡す。コードブロックの式は、残りの値を順に受け取ってモジュールを返す関数になる。

```nix
# import ./example.user.nix の中身
name:
{ lib, host, ... }:
{
  # この規則を選んだ人（name）の設定
}
```

Nix に渡るのは、括弧に書いた余剰引数だけである。purposes はコードブロックの文字を書き換えないので、中に規則の引数名を書いても値にならない。どの値に依存するかは、DSL の一行で読める。

ブロックは、書かれた場所、適用先、引数の組で見分ける。二人が `nixos.unsafe(m, u)` の規則を選ぶと、適用先は同じでも `u` が違うので、二人分の設定が入る。余剰引数のない `nixos.unsafe(m)` は、何人が選んでも一度だけ入る。

### `from` が読む範囲

`unsafe` の式が相対パスで読むファイルは、すべて `from` に含まれていなければならない。purposes は `from` のソースツリーごとに、相対位置を保ったまま Nix store に展開し、そこで式を評価する。`from` にないファイルは展開されないので、checkout に存在していても読めない。DSL ファイルを単独で指定したときは、そのファイルが import する `.nix` も指定する。

通常の構成では、[flake.nix](../../flake.nix) が `props/` と `hosts/purposes.dsl`、`hosts/facts.dsl` に加えて、`props/` の外にある `projects/`、暗号化済みファイルの `secrets/`、キャッシュ配布のスクリプト（`scripts/ci/`）を `from` に含める。展開したツリーと生成した Nix は store にだけあり、リポジトリにはコミットしない。

## 利用目的とホストのモジュールの分担

設定は、次の四か所のどれかに置く。

| 置き場所 | 置くもの |
|---|---|
| `hosts/purposes.dsl` | 全ホスト・全ユーザーの利用目的の `select`、単一母艦サービスの所在などの事実 |
| `hosts/facts.dsl` | 機械ごとの事実（`data_device`、`architecture` など） |
| `hosts/<ホスト>/default.nix` | ホストの値（`networking.hostName`、`system.stateVersion`、`users.users`、パスワードハッシュ、デバイスやホスト固有の値など） |
| `hosts/<ホスト>/hardware.nix` | 機械と platform に固有の設定。生成済みのハードウェア設定、ブートローダー、カーネルやスワップの調整、NixOS-WSL や OCI のモジュール |

共通の組み立て（Home Manager の統合、持ち主の option、起動順序の検査）は [hosts/common.nix](../../hosts/common.nix) が全 NixOS ホストに入れ、管理外のユーザーの保護は各ホストの assertion が担います。

ホストの `imports` は `[ ./hardware.nix ]` とし、会社 PC だけは[隔離の検査](../../hosts/nixos-work-wsl/isolation.nix)も挙げる。この検査は、利用目的を足した結果を調べるものなので、選択で外せる場所に置かない。アカウントの有無は、誰かが利用目的を選んだかどうかに左右されない。

残りの運用と権限は、全ホストで選ぶものでも規則にする。どのホストに何が入り、誰が管理者なのかが、[hosts/purposes.dsl](../../hosts/purposes.dsl) だけで読める。

ホストの `default.nix` は、規則が選ばれたときだけ宣言される option（`local.gamemode` など）に値を入れない。入れると、その利用目的を外しただけで評価が止まる。

規則は、GPU、KVM、センサーのような実機の条件を持たない。評価からは実機が見えないので、DSL に条件を書いても、人が書いた別の宣言と照らし合わせるだけになる。その機械で動く利用目的や能力の事実を書くのは、構成を書く人の責任とする。具体的な入力は、使う場所で確かめる。たとえば `hosts/facts.dsl` の `data_device` がなければマウントの評価が止まり、対象外の system のパッケージは nixpkgs が拒む。書き込み先を間違えると取り返しのつかない処理は、[実行時に確かめる](minecraft-backup.md#マウントを確かめてからリポジトリを使う)。

入れる先のない設定は捨てずに止める。Home Manager の管理外のユーザーがホームを構成する規則を選ぶと、そのホストの assertion（`!(config.home-manager.users ? <名前>)`）が評価を止める。

## 保証の範囲

purposes は、宣言された要求の到達関係、重複除去、矛盾検出、およびマージ後の option 値に対する assertion を保証する。到達関係は全ホストの DSL を一度に展開して求める。そのため [`why` と `remove`](../howtouse/purpose-config.md#利用目的の根拠を調べる) は、要求や `unsafe` ブロックを必要とする選択を、一台の分だけでなく、全ホストから漏れなく挙げる。

`unsafe` ブロックの内部で宣言外に設定された値、外部のネットワークやディスクの状態、実行時の動作は、DSL の保証範囲に含まれない。`why --flake .` は、`unsafe` の中の option を定義したブロックまでたどるが、その値が保たれることは保証しない。

## ホームだけの構成

Home Manager だけで適用する構成は、ユーザーが自分の flake で standalone ホームを作るものです。このリポジトリは NixOS ホストだけを `nixosConfigurations` として組み立て、単独のホームのエントリポイントは出していません（[自分の flake でホームを管理する](../howtouse/users.md#自分の-flake-でホームを管理する)）。

この構成では `plan.standalone <マシン名> <ユーザー名>` を使う。

- `home.*` の要求と `home.unsafe` は、`home-manager.users.<名前>` を取り除き、自分の Home Manager モジュールに入れる。
- 同じマシンに対する `nixos.*` や `account.*` の要求、または別ユーザーのホーム要求が 1 つでも含まれると、`plan.standalone` が評価を止めます（`has requirements outside home-manager.users.<名前>`）。
- 同じホームを NixOS 側と standalone の Home Manager の両方で管理しないでください。このリポジトリは自動の検査を置きません（[注意](../howtouse/users.md#自分の-flake-でホームを管理する)）。

Darwin の評価の fixture は [tests/hosts/test-darwin.nix](../../tests/hosts/test-darwin.nix) があり、[tests/configurations.nix](../../tests/configurations.nix) の `mkDarwinHome` が `plan.standalone` と `home-manager.lib.homeManagerConfiguration` で構成を組み立てます。

### Galois 接続で見る

purposes は、規則の選択 S から要求 F(S) を求める操作と、要求 R のもとで成り立つ規則の集まり G(R) を求める操作を、次の関係で結ぶ。

```text
F(S) ≤ R  ⇔  S ⊆ G(R)
```

構成を作るときは左から右へ使う。S を選び、F(S) をすべて各ホスト・各ユーザーの設定に入れる。CLI（`purposes --candidate ... --have ...`）では逆向きや閉包 `G(F(S))` も調べられる。

この関係が成り立つので、F は単調で、選択の和を要求の結合に移す。

```text
S ⊆ T  ⇒  F(S) ≤ F(T)
F(S ∪ T) = F(S) ⊔ F(T)
```

利用目的 T を足しても F(S) は減らない。要求の全体は、選んだ呼び出しごとの要求を結合したものに等しい。`why` は、選んだ呼び出しを一つずつ調べ、その要求を含むものを集めれば、根拠をすべて挙げられる。`remove` は、残りの選択の要求を求めれば、消えるものと残るものを決められる。ほかの選択の要求を取り消す除外、上書き、条件分岐を DSL に足すと、この関係が崩れる。選んだ呼び出しを一つずつ調べても、根拠を決められなくなる。
