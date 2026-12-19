# 変更の検証

設計: [構成の境界](../architecture/configuration.md)
実装: [check.sh](../../scripts/check.sh) / [flake の check](../../tests/default.nix) / [文書検証](../../scripts/check-docs.py)

## 変更範囲に応じた検証の選択

変更の影響範囲を確実に確認できる最小限の検証を選択してください。毎回デフォルトで一括検証を実行することは避けます。

| 変更範囲 | 選択する検証 |
|---|---|
| ドキュメントのみ | `python3 scripts/check-docs.py .` および `git diff --check` |
| パッケージ | 変更したパッケージを単体でビルドし、既存の installCheck まで確認（後述参照） |
| ホスト・Home Manager モジュール | `bash scripts/check.sh` |
| エディタ設定 | 対象設定ファイルや Lua の構文チェックと、実機での機能確認 |
| システム構成の組み立て、overlay、IFD を伴う評価の変更 | `bash scripts/check.sh --full` |

Nix の評価・ビルドと `scripts/check.sh` は `gce-ts` または `nixos-desktop` に作業ツリーをコピーして実行します。自分用サーバでは `/tmp` のコピーを使います。`nixos-spin713` では実行しません。評価中にも依存の取得・ビルドが起き、`--no-build` でも評価時依存のビルドは防げません。ユーザーから検証を省略するよう指示された場合はそれに従い、未検証であることを明記して報告します。ドキュメント整備の進め方については [文書整備](documentation.md) を参照してください。

## 一時的な検証と恒久テスト

変更の確認は、既定で一時的な検証として行います。恒久テストは、リポジトリに置いて繰り返し実行するテストです（flake の check、[scripts/purposes-cli](../../scripts/purposes-cli/) のテスト、[props/editor/neovim/tests/parser-merge.lua](../../props/editor/neovim/tests/parser-merge.lua) など）。恒久テストは [恒久テストを残す条件](#恒久テストを残す条件) を満たす要件にだけ追加します。恒久テストを足さない変更でも、前節の表で選んだ確認はすべて行います。

### 一時的な検証

一時的な検証は、変更をその場で確かめ、結果だけを報告に残す確認です。次の確認は一時的な検証で行います。

- 実験：上流のモジュールが option の既定値をどう決めるかを、`nix eval` で試します。
- 移行の同等性：移行やリファクタリングの前後で、各ホストの `config.system.path` のストアパスと変更対象の値を比べます（[原因切り分け時の評価手順](#原因切り分け時の評価手順)）。
- 不具合の再現：修正前に失敗したコマンドを、修正後にもう一度実行します。
- その変更だけの確認：足したパッケージが `system.path` に入ったことを、評価した値で確かめます。

一時的な検証は次の手順で行います。

1. 式、スクリプト、比較結果を、リポジトリの外（エージェントの scratch ディレクトリなど）に置きます。Nix の値は `nix eval --apply` や `nix eval --impure --expr` で読み、リポジトリにファイルを足しません。
2. 実行したコマンド、比べた値、結果を報告に書きます。
3. 一時ファイル、check、fixture が作業ツリーに残っていないことを `git status` で確かめます。

### 恒久テストを残す条件

恒久テストは、次の2つを両方満たすときだけ追加し、維持します。

- 将来も守り続ける具体的な要件が1つあり、その要件は利用目的や十分条件の選び方が変わっても成り立つ。要件は、ある機能を選んだときだけ成り立つものでもかまいません。例えば「バックアップを選んだユーザーは、バックアップから元に戻せる」です。このような check は、その機能を選んだ実在のホストとユーザーをすべて確かめ、選んだものがなければ何も確かめません。特定のホストがその機能を選んでいることは前提にしません。
- その要件を破る変更のうち、ほかの保証（purposes の検査、評価の assertion、既存の恒久テスト）をすべて通るものを、観測できる結果（評価した値、ビルドしたファイル、スクリプトの終了状態と出力）で示せる。

新しい恒久テストを書く前に、同じ要件を確かめる既存の恒久テストを探し、それを使うか一般化します。要件がなくなった恒久テストと、ほかの保証が同じ反例を止めるようになった恒久テストは消します。

次の例は条件を満たします。

- ローカルのアダプタの境界：このリポジトリが purposes の plan を読み、コンポーネントの Nix ファイルを NixOS と Home Manager のモジュールにする部分です。`adapter-rejections` は、存在しないファイルを `unsafe` で名指す規則と、同じファイルを名指す2つ目の規則を止めることを確かめます。`adapter-wiring` は、名指されたファイルが補助のファイルを import でき、どの規則も名指さないファイルが読まれないことを確かめます。
- `unsafe` のファイルが持つ実行時の動作と副作用：`activation` は、clone に失敗した後に再実行でき、既存の checkout を変えないことを確かめます。
- ほかの要件から独立した不変条件：ユーザーの分離です。`config-rejections` は、取り込み先が別のユーザーの home を指す構成を止めることを確かめます。

次のものは、恒久テストにも決まりにもしません。

- DSL やホストのファイルに書いた値を、評価結果から読んで同じか比べるテスト（宣言した値の複製）。
- 生成結果の snapshot。
- ホストと利用目的の組み合わせごとのテスト。
- 生成ファイルの書式やメッセージの言い回しなど、要件でない文面を比べるテスト。
- `unsafe` のファイルごとに恒久テストを必須にする決まり。
- どの変更でどの検証をしたかを記録する、変更ごとのメタデータ。検証の根拠は報告に書きます。

### 判断の受け持ち

- 利用目的と、十分条件に何を並べるかは、ユーザーが決めます。恒久テストはその選び方を固定しません。要件を外す変更は、ユーザーが DSL とホストのファイルの差分をレビューして確かめます。
- DSL の構文、要求の代数（`relation` の `lower`、`=`、`has`、`in` の意味）、宣言した要求をマージ後の `config` で確かめる assertion（`moduleFor`）は、上流の [purposes](https://github.com/khimoo/purposes) が受け持ちます。同じ内容を、このリポジトリの恒久テストにしません。
- DSL の到達関係と評価の成功は、実行時の動作を証明しません。設定やファイルが無いことも証明しません。[実行時の依存と状態](../architecture/purpose-config.md#保証の範囲) と、入口が import する Nix モジュールが足す設定は、DSL に現れないためです。実行時の動作は一時的な検証か実機で確かめます。無いことは、評価した値かビルドしたファイルで確かめます。

## GitHub Actions で依存を更新する

[Update flake.lock](../../.github/workflows/update-flake-lock.yml) は週に一度 `nix flake update` を実行し、差分があれば desktop と spin713 のパッケージ集合を評価して `flake.lock` だけの PR を開きます。未マージの自動更新 PR があれば、新しい PR は開かず、既存の PR も上書きしません。PR は手動で確認してマージします。

PR 本文に更新された lock ノードと変更前後の `rev` / `narHash` が出ます。既存の固定値（`rev`、`narHash`、`lastModified`）の更新だけを自動で扱い、入力の増減・参照関係や取得元の変更は自動 PR にせず失敗にします。その場合は手元で変更内容を確認し、通常の PR を作ります。

- 自動で PR を開くには、リポジトリの **Settings → Actions → General → Workflow permissions** で **Allow GitHub Actions to create and approve pull requests** を有効にします。ワークフローは PR を承認・マージしません。
- `main` の Actions タブから手動実行すると、既定では更新と評価だけ行います。PR も開く場合は `publish` を選びます。`GITHUB_TOKEN` で開いた PR の追加チェックは、GitHub 上で書き込み権限のある人が実行を承認するまで待機します。更新ワークフロー内のパッケージ集合評価は PR を開く前に済みます。
- [NixOS package-set evaluation](../../.github/workflows/nixos-package-set.yml) は通常の PR でも2台の `system.path.drvPath` を評価します。システム全体のビルド、すべての assertion、実機での適用は検証しません。失敗は Actions のログと標準メールで確認します。

この段階では GCE でのフルビルド、GCS への配布、実機での適用は自動化していません。

## check.sh

実行には Nix（Flakes 有効）、Python 3、Git、Bash が必要です。なお、世代の切り替え（switch）は行いません。

```sh
bash scripts/check.sh          # 全ホストと全 home の軽量評価、この system の全 check のビルド
bash scripts/check.sh --full   # さらに toplevel と全システムの check を nix flake check で評価
```

引数なしでは、次を順に実行します。変更したファイルから対象を選ぶことはしません。入力が変わっていない check は Nix が前回のビルド結果を使うので、変更に関係する check だけが実際に動きます。

1. 全 NixOS ホストの assertions と `system.path` の drvPath、全 `homeConfigurations` の activation の drvPath を評価します。
2. 実行中の system の check をすべてビルドします（`--keep-going`）。文書検証（`docs`）と [scripts/purposes-cli](../../scripts/purposes-cli/) の単体テスト（`purposes-cli`）も check に含まれます。
3. `scripts/purposes.sh graph-options` で、purposes CLI が実在の全ホストの plan を読めることを確かめます。CLI が使う [diagnostics.nix](../../scripts/purposes-cli/diagnostics.nix) は、ほかの check では評価しません。
4. `git diff --check` で差分の空白を検査します。

`--full` は、さらに `nix flake check --all-systems --no-build` を実行します。各ホストの `system.build.toplevel` と、aarch64-darwin を含む全システムの check を評価します。Haskell 版 `purposes`（IFD）の結果は手順 1 と 2 で作られるので、`--no-build` でも読めます。

一部だけを確かめるときは、check や評価を直接実行します。

```sh
nix build --no-link .#checks.x86_64-linux.privacy        # 1つの check
nix build --no-link .#checks.x86_64-linux.{adapter-wiring,adapter-rejections}
nix eval --json .#checks.x86_64-linux --apply builtins.attrNames   # check の一覧
```

ホストを1台だけ評価する手順は [原因切り分け時の評価手順](#原因切り分け時の評価手順) を参照してください。

### check の置き場所

check は、[恒久テストを残す条件](#恒久テストを残す条件) を満たす要件にだけ追加します。まず同じ要件を確かめる既存の check を探し、そこに条件を足します。check は [tests/default.nix](../../tests/default.nix) が集めます。一つの機能だけの check は、その機能のディレクトリの `tests/default.nix`（[props/desktop/niri/tests/default.nix](../../props/desktop/niri/tests/default.nix) など）に置き、テストのスクリプトも同じ `tests/` に置きます。tests/default.nix は `props/` の下の `tests/default.nix` をすべて読みます。一つの機能に属さない check は、次の3つのファイルに分けます。2つのファイルが同じ名前の check を定義すると、評価が止まります。

| ファイル | 確かめること |
|---|---|
| [tests/adapter.nix](../../tests/adapter.nix) | ローカルのアダプタ（[lib/purpose-config.nix](../../lib/purpose-config.nix) など）が plan をモジュールにすること（`adapter-wiring`）と、誤った構成を止めること（`adapter-rejections`）。[tests/purpose-config](../../tests/purpose-config/) の小さな props とホストを使います。 |
| [tests/invariants.nix](../../tests/invariants.nix) | 利用目的の選び方によらない要件。ユーザーの分離と、会社 PC・クラウドの VM・画面共有へ私的なデータを出さないこと（`privacy`）、起動とファイルの安全（`boot-safety`、`home-safety`）、2つの生成ファイルの一致（`config-consistency`）、コンポーネントが危険な構成を止めること（`config-rejections`）。 |
| [tests/repository.nix](../../tests/repository.nix) | リポジトリの文書とコマンド（`docs`、`purposes-cli`、`flake-deploy`）、`projects/` の各プロジェクトのテストと、2つのプロジェクトの組み合わせ（`gpu-queue-translation`）、overlay のパッチ（`smart-splits-kitty`）。 |

要件の条件は、`holds` に「要件の説明 = 真偽値」の attrset として渡します。偽になった要件の説明が、ビルドの失敗として表示されます。生成を止める構成は `rejects` で確かめます。

- 実在のホストで成り立つ要件は、flake の `nixosConfigurations` を読みます。機能を選んだ実在のホスト・ユーザーをすべて確かめ、ホスト名で対象を決めません。
- 複数のユーザーの違いが要る要件（ユーザーの分離）と、生成を止める構成は、架空のホスト `tests/hosts/<名前>.nix`（実在のホストと同じく `framework.host` を返すファイル）を使います。架空のホストは、持ち主の値として [tests/owner.nix](../../tests/owner.nix) を読みます。持ち主の値を差し替えて生成が止まることを確かめるときは、`rejects` の `owner` に attrset を渡します。
- `nixos-desktop` などのホスト名を、check の対象を選ぶために書きません。

### 評価の範囲

既定の実行の評価は、各ホストの assertions、`system.path`、home の activation までです。toplevel のビルドや実機の動作確認を意味しません。

`niri-config` は、Niri を使う実在のユーザーの KDL を、flake の入力 `niri`（khimoo/niri の overlay ブランチ）で読みます。nixpkgs の Niri 26.04 は Super 単押しのバインドも `overlay` の節も読めないので、構文の確認には使えません。

Git flake は未追跡（untracked）ファイルを認識しません。新規ファイルは必ず `git add <path>`（差分をステージングしたくない場合は `git add -N <path>`）を実行してから検証してください。また、lock ファイルの更新作業は検証作業と切り離して扱います。

## 確認できないこと

本人のローカルチェックアウト環境や秘密鍵にはアクセスしないため、実際のネットワーク通信を伴う操作や実環境への適用は行いません。Darwin 構成は Linux 上でも評価自体は可能ですが、macOS 用バイナリのビルド、activation、GUI の動作までを検証したことにはなりません。また、外部リンクの到達性やドキュメント内容自体の正確性も、自動リンク検証の対象外です。

## 対象別の確認手順

パッケージ更新時は、リポジトリのルートで対象パッケージを単体ビルドし、installCheck まで実行します。
Happy の実行例:

```sh
nix build --impure --expr '(builtins.getFlake (toString ./.)).nixosConfigurations.nixos-desktop.pkgs.callPackage ./props/agents/happy { }'
```

上記の `happy` を `dpt-rp1-py` に置き換えることで、そのパッケージ定義を確認できます。
overlay 適用済みのパッケージは、Graphify を例にすると以下で確認します。

```sh
nix build --impure --expr '(builtins.getFlake (toString ./.)).nixosConfigurations.nixos-desktop.pkgs.graphify'
```

末尾の `pkgs.graphify` を `pkgs.claude-code`、`pkgs.codex`、`pkgs.antigravity-cli`、`pkgs.hermes-agent`、`pkgs.hermes-desktop` に置き換えると、llm-agents.nix から導入する各ツールを確認できます。

各コマンドの動作確認は、ビルド結果として生成された `result/bin/<コマンド>` を使って行います。

- activation: dry-run の実行と、失敗後の再実行が可能かを確認します。実際の秘密鍵の復元やリポジトリの clone については、ユーザー自身が対象環境で確認してください。
- Neovim: Lua の構文チェックと対象機能の実機確認を行います。live checkout への変更は rebuild を待たずに即時反映されます。

Neovim における Markdown パーサー指定のマージ処理は、lazy.nvim 導入済みの Neovim を使用し、リポジトリのルートから確認します。プラグインのダウンロードやパーサーのビルドは不要です。

```sh
nvim --headless -n -u NONE -i NONE -l props/editor/neovim/tests/parser-merge.lua
```

[回帰チェック](../../props/editor/neovim/tests/parser-merge.lua) では、実際の lazy.nvim のマージ処理を利用し、共通 spec と Markdown spec の読み込み順を入れ替えても必要なパーサーが保持されることを確認します。背景の詳細は [spec マージの設計](../architecture/neovim/spec-merge.md) を参照してください。

構成の適用は、ユーザー自身が README に記載されたコマンドに従って実行し、実行結果や必要に応じた復旧手順を確認してください。

## 原因切り分け時の評価手順

以下はリモートの検証用コピーで実行します。設定エラーや警告の切り分けでは、全体の toplevel より対象を絞った属性値を先に確認します。

```sh
h=nixos-desktop
nix eval --json .#nixosConfigurations.$h.config.assertions \
  --apply 'as: map (a: a.message) (builtins.filter (a: !a.assertion) as)'
nix eval --json .#nixosConfigurations.$h.config.warnings
nix eval --raw .#nixosConfigurations.$h.config.system.path.drvPath
nix eval --raw .#nixosConfigurations.$h.config.system.build.etc.drvPath
```

ただし、この切り分け用の評価では home-manager-files のようにビルド時に初めて発生するエラーは検出できず、devShells も対象外となります。最終的には冒頭の選択基準に従い、対象のビルドや check、または必要に応じて一括検証を行ってください。

リファクタリング時に挙動の変化がないことを確認する場合は、`config.system.path` のストアパスと、変更対象の値の評価結果を適用前後で比較します。`system.build.toplevel` を含む評価はリモートで行います。なお、`nix-diff` は入力が変化した derivation の環境比較を省略する場合があるため、「差分が出なかったこと」だけをもって変更なしの根拠としないよう留意してください。
