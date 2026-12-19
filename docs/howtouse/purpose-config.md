# ユーザーが選ぶ利用目的ごとの設定

[リポジトリの基本方針](../../README.md#基本方針)
設計: [purpose-config.md](../architecture/purpose-config.md)
実装: [props/](../../props/)（コンポーネント）/ [hosts/](../../hosts/)（ホスト、ユーザー）/ [lib/purpose-config.nix](../../lib/purpose-config.nix)（ホストのファイルが使う枠組み、評価と検査）/ [lib/configurations.nix](../../lib/configurations.nix)（NixOS と Home Manager への反映）/ [scripts/purposes-cli](../../scripts/purposes-cli/)（`why`、`explain`、`affected`、`graph`）

[props/](../../props/) の DSL ファイル（`.dsl`）に、すべてのコンポーネントの規則（十分条件）を書きます。設定の処理は、規則が `unsafe("<ファイル>.nix")` で名指す、DSL ファイルと同じディレクトリの Nix ファイル（入口）に書きます。入口が使うスクリプト、設定ファイル、パッケージ定義、その機能だけのテストも同じディレクトリに置きます。どのコンポーネントが有効になるか、どのファイルを使うかは DSL だけで決まります。DSL ファイルは分野ごとのディレクトリに分けてありますが、ホストが `props` に挙げたすべての DSL ファイルが1つの名前空間になり、規則はほかのファイルの規則を名前だけで呼べます。
各ホストの設定ファイル `hosts/<ホスト名>/default.nix`（standalone Home Manager では `hosts/<構成名>/default.nix`）は、`framework.host` に `props` と値を渡します。`machine` でハードウェアプロファイルを指定し、`users` の各ユーザーの `purposes` でユーザーごとの利用目的（コンポーネント群）を選択します。

各ユーザーで有効になるコンポーネントは、ハードウェアプロファイルおよび利用目的から十分条件のつながりをたどることで決定されます。NixOS や Home Manager の switch の評価がこの計算も行うため、手動でコマンドを実行する必要はありません。

設計原則は「値はホストのファイルに、処理はコンポーネント定義に書く」です。ホストやユーザー固有の値は `hosts/<ホスト名>/default.nix` に、リポジトリ所有者の共通値は `hosts/owner.nix` に記述します。

## 利用目的を選ぶ・外す

ホストファイルの `users` にある各ユーザーの `purposes` に対し、利用目的となるコンポーネント名を追加または削除します。

```nix
{ framework }:
framework.host {
  props = [ ../../props ];
  machine = "machine_nixos_spin713";
  users = [
    {
      name = "pomu";
      purposes = [ "programming" "read_materials" ];
    }
  ];
  # ...
}
```

`props` には、ホストが使う DSL ファイルかそれを含むディレクトリを挙げます。ディレクトリは下の階層の `.dsl` をすべて含みます。実在のホストはすべて `../../props` を挙げます。

- **利用目的を外した場合**: そのユーザーにおいて、該当の利用目的からのみ導出されていたコンポーネントが除外されます。除外されたコンポーネントの Home Manager 設定はユーザー環境から削除されますが、他ユーザーで有効なコンポーネントのシステム設定（NixOS 設定）はそのまま残ります。
- **`purposes = [ ]` とした場合**: ハードウェアプロファイルから導出されるコンポーネントのみが適用されます（`purposes` キー自体の指定は全ユーザーで必須です）。

## 十分条件を編集する

DSL ファイルの規則には、同時に有効にするコンポーネント、設定値、リストに含めるパッケージを書けます。

```text
google_chrome <= {
  gui,
  pkgs.google-chrome in home.home.packages
}
network_manager <= {
  nixos.networking.networkmanager.enable = true
}
kitty <= { unsafe("kitty.nix"), dotfiles_mode, fonts, pkgs.kitty in home.home.packages }
linux <= { unsafe("linux.nix") }
```

最初の `home.` は Home Manager、`nixos.` は NixOS を指定します。続く部分が option のパスです。`=` は最終値の一致を、`in` と `has` は最終リストに含まれることを検査します。別のモジュールが `mkForce` で要求を消すと検査が失敗します。

すべてのコンポーネントは、DSL に引数のない規則を持ちます。中身のない規則（`x <= {}`）は評価が止まります。

右辺のコンポーネント名をグラフでは `requires` と呼びます。未定義の名前、重複定義、循環はエラーです。
ホストやユーザーの値を使う計算、寄与、マシンの前提条件（`needs`）は、規則が名指す `.nix` に書きます。静的な設定だけなら DSL の1規則で完結します。

### Nix のファイルを規則で名指す

コンポーネントの入口の `.nix` は、その規則に `unsafe("<ファイル>.nix")` を書いて名指します。ファイルは、規則を書いた DSL ファイルと同じディレクトリに置きます。評価は名指されたファイルだけをコンポーネントとして import し、ファイル名を規則の名前から推測しません。入口は、補助のファイルを普通の Nix と同じく相対パスで読みます（`imports = [ ./portals.nix ];`、`pkgs.callPackage ./hhkb-bt-audio { }`、`./agent-sync.sh`）。

```text
bluetooth <= {
  unsafe("bluetooth.nix"),
  nixos.hardware.bluetooth.enable = true
}
```

- コンポーネントの名前は規則の名前です。参照や `needs`、`purposes`、`roles` に書くのも規則の名前です。ファイルには規則と同じ名前を付ける慣例ですが、`renamed <= { unsafe("implementation.nix") }` のように別の名前も付けられます。そのときも、同じ名前のファイル `renamed.nix` が `renamed` で使われることはありません。
- ファイルはリポジトリからのパス（`props/editor/sshfs/util_linux.nix` など）で区別します。別のディレクトリの DSL ファイルなら、同じ名前のファイル（`unsafe("component.nix")`）を別々の規則が名指せます。
- 1つのファイルを名指せる規則は1つだけです。2つの規則で同じ処理を使うときは、ファイルを名指す規則を両方の規則の右辺に書きます。
- 1つの規則が名指せるファイルは1つだけです。
- 引数を持つ規則は `unsafe` を書けません。ファイルは規則の引数を受け取れないためです。
- どの規則も名指さないファイルは、入口から読まれない限り評価されません。テスト（`tests/`）、入口が読む補助の `.nix`、パッケージ定義を同じディレクトリに置けます。そのため、規則に `unsafe` を書き忘れたファイルも評価を止めず、使われないままになります。新しい入口を足したら、対象のホストを評価して設定が入ったことを確かめます。
- 1つのコンポーネントが複数のユーザーや複数の規則から有効になっても、ファイルはホストの NixOS とユーザーごとの Home Manager に1回ずつ入ります。

### 参照と寄与の相手は規則で選ぶ

`.nix` の関数が仮引数で値を読む相手（参照）と値を送る相手（寄与）は、その関数の持ち主の規則が（ほかの規則を経由してもよいので）`requires` に含めていなければなりません。仮引数はコンポーネントを有効にしません。含めていないと、評価は相手の名前を示して止まります。

```text
kitty <= { dotfiles_mode, fonts, pkgs.kitty in home.home.packages }
```

`kitty.nix` は `fonts` の公開値（端末のフォント）を読み、`dotfiles_mode` に寄与するので、`kitty` の規則に両方を書きます。2つのコンポーネントが互いの値を必要とするときは、共有する値を3つめのコンポーネントに移し、両方の規則がそれを含めます（`gui` と `kitty` が共に `fonts` を含める形）。

### 引数を持つ規則

規則は引数を取れます。呼び出しの引数ごとに別の具体化（ground call）ができ、`why` や `graph` でも `font_preference("PlemolJP Console NF")` のように別の名前で表示されます。引数には文字列、数、真偽値、`pkgs.*`、それらのリストを渡せます。

```text
font_preference(monospace) <= {
  home.fonts.fontconfig.enable = true,
  home.fonts.fontconfig.defaultFonts.monospace = [monospace, "IBM Plex Mono", "Noto Sans Mono CJK JP"],
  ...
}
fonts <= { font_preference("PlemolJP Console NF") }
```

引数を持つ規則は DSL だけで完結し、`unsafe` で `.nix` を名指せません。ホストの `purposes` や `machine` に書けるのは引数のない規則だけです。

順序や重複も指定する場合は、リスト全体を `=` で書きます。別の目的が同じリストやその要素の所属を要求しても、要素は増えません。別の順序や、リストにない要素を要求すると矛盾します。DSL にリストの連結や並べ替えはありません。`.nix` の関数は仮引数 `requirements` で、自分の規則がたどって要求する代入値を読めます（`fonts.nix` の `requirements.home.fonts.fontconfig.defaultFonts`）。

## プラットフォームの事実

ホスト環境によって導入可否が変わるコンポーネントは、ホスト名ではなく「プラットフォームの事実」を条件として扱います。

- **ハードウェアプロファイル（`kind = "machine"`）**: ホストファイルの `machine` キーでのみ指定可能です。他のコンポーネントの `requires` に含めることはできません。
- **プラットフォームの事実（`kind = "machine_fact"`）**: 設定では用意できないホスト固有の物理的・環境的性質です（例: `x86_64_linux`、`nixos_system`（NixOS 設定を生成可能）、`rocm_compute`（ROCm による GPU 計算が可能）、`local_kvm`（KVM 仮想マシンを実行可能））。

プラットフォームの事実はハードウェアプロファイルの `requires` にのみ記述でき、利用目的やツールの `requires` に書くことは禁止されています（利用目的を選択しただけで「KVM を動かせる」といった事実が真になってしまうのを防ぐためです）。新しいホストを追加する際は、対応するハードウェアプロファイルの `requires` にそのプラットフォームの事実を列挙します。

プラットフォームの事実を前提とするコンポーネントは、`needs` にその事実を列挙します。`needs` は十分条件のうち「インストールによって自前で用意できない前提条件」を表し、評価はそのコンポーネントを追加するのではなく、前提条件が満たされているかを検証します。

```nix
# props/media/mimikopi.nix
{ pkgs }:
{
  needs = [ "x86_64_linux" "rocm_compute" ];
  # ...
}
```

`needs = [...]` は有効コンポーネント決定後の検証フェーズでチェックされます。有効化対象のユーザーが存在するホスト上で指定の事実が満たされていない場合、不足している項目名を明示して評価を停止します。たとえば `make_music` の `requires` に `mimikopi` が含まれている場合、ROCm を持たないホストで `make_music` を選択すると評価時にエラーになります（同様に `windows_vm.nix` の `needs = [ "nixos_system" "local_kvm" ]` により、WSL 上で `write_doc_with_windows` を選んだ場合もエラーになります）。

どのホストでどのコンポーネントを有効にするかは、ユーザーがホストごとに選ぶ利用目的によって一意に決定されます。特定のホストや組み合わせに応じてオン/オフを切り替える条件分岐を書く場所はありません。2つのコンポーネントが揃って初めて必要になる機能は、双方を前提とする利用目的の `requires` に並べて定義します（例: `program_on_home_server` における `direnv_on_sshfs`）。

※ハードウェアプロファイルを持たないテスト用ホスト（`tests/hosts/`）に限り、例外的にプラットフォームの事実を `purposes` に直接指定できます。

## 自分用サーバとクライアント

ホストごとの責務の分離方針については [構成の境界](../architecture/configuration.md#ホストによる違いを受け持つ場所) を参照してください。物理的な条件（プラットフォームの事実）で決まらない差異は、「自分用サーバ（サービス提供側）」と「クライアント（サービス利用側）」に役割を分離して管理します。「どのホストで動かすか」をホスト側にベタ書きすると、組み合わせの管理が煩雑になるだけでなく、「1台限定のサービスを誤って2台に記述した際に弾く仕組み」が別途必要になるためです。

- **サーバ側**: サーバ役となるホストのユーザーが、`purposes` に `expose_services` と各サービス用コンポーネント（`serve_quaderno_archive`、`serve_xsaved`、`xsaved_data`、`xsaved_web_socket`、`xsaved_web_resident`、`xsaved_backup`、`serve_workspace`、`serve_alook`、`serve_remote_desktop`、`serve_builds`、`serve_kvm_builds`、`stay_awake`）を指定します。`expose_services` が実行ユーザーの linger を有効化します。
- **クライアント側**: `use_quaderno_archive`、`use_xsaved`、`use_alook`、`use_remote_desktop` などのクライアント用コンポーネントが SSH でサーバに接続します。これらは直接接続先を保持せず、接続手段である `find_home_server` のみを `requires` に指定します。`find_home_server` は鍵（`lan_ssh_key`）を配置し、`connect_ssh_tailnet` 経由で Tailnet に参加して接続名（`desktop-ts` や `gce-ts` など）の Host ブロックを設定します。
  - サーバ自身の上でクライアント機能を使う場合も、同一の手順で自身に接続します。
  - 会社の WSL で誤って選択された場合は、WSL のハードウェアプロファイル内の assertion（[isolation.nix](../../hosts/nixos-work-wsl/isolation.nix)）によって評価が停止します。
  - クライアントを利用目的にまとめた例として、spin713 の `program_on_home_server`（ファイルを SSHFS でマウントし、ビルドや Alook を自分用サーバで実行する構成）があります。
- **外部サービス利用側**: PyPI や uv の Python 配布など外部サービスを利用する場合は、利用側の手段のみを記述します（例: `use_uv` は `requires` に `nix_ld` を指定）。

### 接続先の自動解決

接続先ホストを静的に記述する必要はありません。`find_home_server` は引数 `roles` を参照し、`expose_services` が有効なユーザーが存在するホスト群から、各 `serve_*` を提供する唯一のホストとアカウントを特定します。そして公開値 `services` を通じて、各サービスコンポーネント（`serve_xsaved` など）に実行ホスト名、ユーザー名、接続名（`desktop-ts` など）を伝達します。サーバホスト固有の値（xsaved の `web_port` など）は `machines` から取得されます。

以下のような不正な状態が検出された場合、`find_home_server` は設定生成をエラーで中断します。

- `expose_services` を持つホストが 1 台も存在しない
- 同一の `serve_*` サービスを複数のサーバまたは複数ユーザーが動かしている

※サーバ側ホストの `purposes` を変更すると、クライアント側ホストの設定生成結果にも影響します。サーバ側の変更後はクライアント側でも switch を実行してください。

## ホストとユーザーの値

ホストファイル内の以下のキーは、Flake が構成を組み立てる際に読み込まれます。

| キー | 説明 |
|---|---|
| `props` | ホストが使う DSL ファイルとディレクトリのパスのリスト。値としてコンポーネントには渡りません |
| `system` | `x86_64-linux` などのシステムアーキテクチャ |
| `kind` | `nixos`（NixOS 構成）または `home`（standalone Home Manager）。指定のないファイルは構成生成を行わず、テスト用の架空ホストとして扱われます |
| `state_version`、`timezone` | NixOS / Home Manager の stateVersion およびタイムゾーン |
| `machine` | ハードウェアプロファイル名。省略した場合はユーザーの `purposes` のみからコンポーネントを決定します（テスト用） |
| `users` | ユーザーの項目のリスト。各項目に `name`、`purposes`、`admin`、`home_manager = false`（Home Manager 非使用）、`initial_hashed_password` などを書く |

コンポーネント側からは、以下の引数を介して設定値を参照できます。

- **`host` 引数**: `machine` と `purposes` 以外のキーを参照できます（例: `host.echo_cancel_source`）。
- **`machines` 引数**: 全ホストの設定値を attrset で参照できます（例: `machines.all."nixos-desktop".system`）。
  - ※`host.users` および `machines` からは `purposes` と `machine` が事前に除外されています。コンポーネントが「どのコンポーネントが有効化されているか」を値として直接読み取ることはできません。
- **`user` 引数**: 各ユーザーの項目の `name` と `purposes` 以外のキーを参照できます（例: `user.xsaved`）。項目の中に attrset（`xsaved = { database = "xsaved"; };` など）を書いてユーザーごとのパラメータを定義できます。
- **`owner` 引数**: `hosts/owner.nix` に定義された値を参照できます（例: `owner.git_username`）。全ホスト・全ユーザーで共通の値となります。ただし、設定が生成されるのは `owner` を参照するコンポーネントがそのユーザーで有効な場合に限られます。
- **`roles` 引数**: 役目を持つコンポーネント（定義に `role = true` を指定したもの）が「どのホストの誰に対して有効化されているか」を取得できます。`roles.hosts."nixos-desktop".pomu` は、そのユーザーで有効な役目コンポーネント名のリストを返します（役目を持たないユーザーやホストは含まれません）。
  - 有効コンポーネントの決定は値の評価前に完了しているため、評価は全ホストの構成を事前に解決してから各関数を呼び出します。
  - `roles` は接続先やホスト名の解決のためにのみ使用し、「設定値を出力するかどうか（空にするかどうか）」の条件分岐に使用してはなりません（[規則 A](../architecture/purpose-config.md#有効無効の決定規則-a)）。

## コンポーネント定義の記述

規則が `unsafe` で名指す、DSL ファイルと同じディレクトリのファイルが、その規則のコンポーネントの処理になります（[Nix のファイルを規則で名指す](#nix-のファイルを規則で名指す)）。ファイルは次の属性を持つ attrset です。`pkgs` などのモジュールの引数を使うファイルは、NixOS のモジュールと同じく、使う引数を受け取る関数にします。補助の値や関数は `let` に置きます。

```nix
{ pkgs }:
{
  needs = [ "nixos_system" ];
  writes = { gui_apps }: [
    { target = "gui_apps"; kwargs = { pkg = pkgs.zathura; desktop = "org.pwmt.zathura-pdf-mupdf.desktop"; mime = [ "application/pdf" ]; }; }
  ];
  home = { }: { home.packages = [ pkgs.sshfs ]; };
  user_nixos = { user }: { users.users.${user.name}.extraGroups = [ "fuse" ]; };
}
```

| 名前 | 説明 |
|---|---|
| ファイルの引数 `{ config, lib, pkgs, inputs }` | 関数が動くモジュール（NixOS か、そのユーザーの Home Manager）の引数。使うものだけを書く。`config` は `config.lib`（`config.lib.file.mkOutOfStoreSymlink` など）だけを持つ |
| `public = { ... }: { ... }` | 公開値の attrset を返す関数 |
| `writes = { ... }: [ ... ]` | 寄与のリストを返す関数。1 件は `{ target = "相手"; value = 値; }`、`accept` を持つ相手には `{ target = "相手"; kwargs = { ... }; }` |
| `accept = { 名前, 名前2 ? 既定値 }: 値` | 寄与を受け取るコンポーネントが、受け付ける `kwargs` の名前を宣言する関数。評価がこの関数を呼んだ返り値が寄与値になる。仮引数の名前は受け付ける名前であり、他の関数と異なりコンポーネント名を表さない |
| `nixos = { ... }: { ... }` | システム全体の NixOS の設定。NixOS のモジュールと同じ形（`services.foo.enable = true;`、`imports = [ ... ];`）を返す。ホストごとに1回呼ぶ |
| `home = { ... }: { ... }` | ユーザーの Home Manager の設定。有効なユーザーごとに呼ぶ |
| `user_nixos = { ... }: { ... }` | そのユーザーだけの NixOS の設定（`users.users.<名前>.extraGroups` など）。有効なユーザーごとに呼び、NixOS の構成に入る |
| `needs = [ ... ]` | 十分条件のうち、前提となるプラットフォームの事実。対象ユーザーが存在するホスト上で満たされていない場合エラー |
| `kind = "..."` | `"machine"`（ハードウェアプロファイル）または `"machine_fact"`（プラットフォームの事実）。通常の利用目的やツールには指定しない |
| `role = true` | 役目コンポーネントの印。他ホストのコンポーネントが `roles` 引数経由で有効ユーザーを検出可能になる |

- **値は Nix のまま書く**: パッケージは `pkgs.sshfs`、実行ファイルは `lib.getExe' pkgs.util-linux "findmnt"`、スクリプトは `pkgs.writeShellApplication { ... }`、flake の入力は `inputs.memex-nix.homeModules.memex` のように書きます。リポジトリのファイルは `./agent-sync.sh` や `../tests/hhkb-bt-audio.py` のようにこのファイルからの相対パスで指します。
- **ユーザー依存値の制約**: `nixos` 内でユーザー依存の値（`user` や、ユーザー依存の値を参照している `public` の値など）を読み取ることはできません。ユーザーごとの NixOS の設定は `user_nixos` に書きます。
- **合わさった値は読まない**: `public`、`writes`、`accept` はファイルの引数の `config` を読めません。`nixos`、`home`、`user_nixos` が読める `config` も `config.lib` だけです。ほかのコンポーネントの値は参照（仮引数）で受け取ります。
- **呼び出し頻度**: `public` および `writes` は、ユーザー依存の値を参照している場合はユーザーごとに、参照していない場合はホストごとに 1 回呼び出されます。どちらも、値を使う設定が属するモジュール（NixOS か Home Manager）の `pkgs` で評価されます。
- **引数の解決**: 各関数の仮引数名が参照先コンポーネント名に対応し、対象コンポーネントの公開値が渡されます（例: `util_linux.findmnt`）。仮引数に `...` や既定値は付けません。`writes` の `target` には `writes` の仮引数名を文字列で書きます。`accept` に存在しない名前を渡した場合のエラーは、受け取る側ではなく寄与する側の評価時に発生します。
- **特殊な引数**: `host`、`user`、`machines`、`owner`、`roles` は評価が渡す引数です（定義ファイルは存在しません）。ホストのファイルに書いた値のほか、`host.system`、`host.linux`、`host.darwin` や `user.name`、`user.home` などを持ちます。`incoming`（`nixos`、`home`、`user_nixos` のみ）は自身宛ての寄与値の一覧（`source`、`value`）、`requirements` は自分の規則がたどって要求する代入値です。
- **同じモジュールを使う2つのコンポーネント**: Nix のモジュールの仕組みは、同じ関数のモジュールを2回 import すると設定を2回入れます。2つのコンポーネントが同じ外部モジュールを要るときは、そのモジュールを import するコンポーネントを作り、両方の規則に含めます。
- **暗黙の依存の明示**: 生成された値を Lua やシェルスクリプトなど評価の外で参照し、その実行系が別コンポーネントで有効化される場合は、依存関係を自動検出できません。そのため、実行環境を提供するコンポーネントを明示的に `requires` に含める必要があります（例: `tinymist_on_sshfs` の規則は、`nvim_lsp` が読み込む Lua 設定値を出力するため `nvim_lsp` を含めます）。

## 禁止事項（エラーとなる書き方）

以下の記述を行った場合、構成の評価がファイル名か規則の位置（`props/editor/sshfs/sshfs.dsl:9:1` のような DSL ファイルの行と列）を示して停止します。

- 中身のない規則を書く
- `unsafe` が存在しないファイル、または通常のファイルでないもの（ディレクトリ、シンボリックリンク）を名指す
- 2つの DSL ファイルに同じ名前の規則を書く（両方の位置を示します）
- 1つのファイルを2つ以上の規則が名指す、1つの規則が2つ以上のファイルを名指す、引数を持つ規則が `unsafe` を書く
- 関数が参照・寄与する相手を、その関数の持ち主の規則が `requires` に（たどって）含めていない
- `public`、`writes`、`nixos`、`home`、`user_nixos` の仮引数に既定値を付ける、またはコンポーネント名でない名前を書く（`pkgs` などはファイルの引数に書く）
- `writes` が仮引数に宣言していないコンポーネントを `target` に書く、または `incoming` を受け取らない相手に寄与する
- `needs` にプラットフォームの事実（`kind = "machine_fact"`）以外のコンポーネントを指定する
- `accept` を持つコンポーネントに `value` で寄与する、または `accept` を持たないコンポーネントに `kwargs` で寄与する
- `accept` を定義しているにもかかわらず、`nixos`、`home`、`user_nixos` のどれも `incoming` を仮引数に取らない
- `nixos` 内でユーザー依存の値を読み取る
- 有効化されているにもかかわらず、`nixos`、`home`、`user_nixos` が `{ }` を返し、その範囲で何も寄与しない（設定出力を実質的にスキップする行為）
- ユーザー単位で呼び出される `writes` が、`home` と `user_nixos` のどちらでも `incoming` を受け取らないコンポーネントに寄与値を送信する
- ホスト設定ファイルのルートに `purposes` を書く、またはユーザーの項目で `purposes` の指定を省略する
- `framework.host` に `props` を渡さない、またはパスでない値を `props` に書く
- `machine` に `kind = "machine"` 以外のコンポーネントを指定する、またはハードウェアプロファイルを `requires` や `purposes` に指定する
- プラットフォームの事実をハードウェアプロファイル以外の `requires` に記述する、あるいはハードウェアプロファイルを持つホストの `purposes` に記述する
- コンポーネントが有効なユーザーが存在するホストにおいて、そのコンポーネントの `needs` に列挙されたプラットフォームの事実が満たされていない

関数が宣言していない仮引数は Nix が受け取りを拒否します。宣言したのに使わない仮引数と、`builtins.readFile` などでリポジトリのファイルを読む書き方、`mkIf` で設定を空にする書き方は、評価では止まりません。レビューで見つけます（[設計](../architecture/purpose-config.md#値の流れ規則-b)）。

## 変更の影響範囲を確認する

[scripts/purposes.sh](../../scripts/purposes.sh) が調べるコマンドの入口です。どのディレクトリからでも実行できます。system はホストのファイルから読むので指定しません。

特定コンポーネントの変更による影響範囲を確認するには、`explain` を実行します。

```sh
scripts/purposes.sh explain nixos-spin713 util_linux
```

対象コンポーネントを参照しているコンポーネント、値を寄与しているコンポーネント、および対象コンポーネントが値を出力している設定オプションの一覧が表示されます。

あるコンポーネントが特定のユーザーでなぜ有効化されているのか（ハードウェアプロファイルまたは `purposes` からの到達経路）を調べるには、`why` を使用します。利用目的を外しても残留するコンポーネントがある場合、他のどの利用目的に依存しているかが可視化されます。

```sh
scripts/purposes.sh why nixos-spin713 pomu util_linux
```

変更したファイルから検証すべきコンポーネントとホストを求めるには `affected` を使います（[設計](../architecture/purpose-config.md#変更が影響する範囲)）。[scripts/check.sh](../../scripts/check.sh) が内部で使います。

```sh
scripts/purposes.sh affected props/editor/sshfs/util_linux.nix
```

## コンポーネントのつながりと option をグラフで見る

`graph` は、全ホストの構成を1つの HTML に書き出します。

```sh
scripts/purposes.sh graph /tmp/purposes-graph.html
```

option の最終値を求めるために全ホストの NixOS を評価するため、完了までに数分かかります。負荷の高い処理となるため、デスクトップ以外のホスト（特に `nixos-spin713`）では実行しないでください。
最終値は Flake から評価されるため、Git で追跡されていないファイルは反映されません。未追跡の element はグラフ上には表示されますが、最終値が「«値なし»」となります。

書き出された HTML をブラウザで開きます（グラフ描画ライブラリ Cytoscape を CDN 経由で読み込むため、開く際にネットワーク接続が必要です）。
開いた直後はホストのみが表示されます。各ノード右側の `▸N` ボタンで前方ノードを展開し、左側の `◂N` ボタンでホストまでのバックリンクを展開できます。再度クリックすると閉じます。ノードを開閉しても、既存の表示位置は維持されます。

ノードの種類は以下の5つです。

- **ホスト**: `hosts/<ホスト>/default.nix`
- **ユーザー**: `hosts/<ホスト>/default.nix`（該当ユーザーの `name` 行をハイライト）
- **element**: 規則を書いた DSL ファイル（規則の行をハイライト）と、規則が名指す `.nix`（有効なホストやユーザーの数にかかわらず1つのノードとして表示）
- **書いた値**: 書いた element の `.nix` ファイル（option パス文字列を検索して該当行をハイライト）。先頭行にその値を書いているホストやユーザーが並び、同一の値は1つのノードに集約されます
- **option の最終値**: option を宣言している nixpkgs または Home Manager のモジュール（宣言行をハイライト）。NixOS の option はホストごと、Home Manager の option はホストとユーザーごとに分かれます

※最終値は、複数の element が書いた値に対し、コンポーネント定義の外のモジュール（nixpkgs や Home Manager の標準モジュールなど）の値や既定値を NixOS のモジュール機構が統合して決定します。
※element が option そのものではなく option の値の内側に書き込んでいる場合（例: `programs.git.settings.init.defaultBranch` が `programs.git.settings` 内のキーである場合）、最終値ノードにはパスを先頭からたどって最後に合致した option（この例では `programs.git.settings`）の宣言が表示されます。

ノードをクリックすると、右側のパネルに対応するソースファイルが表示されます。
HTML は実行時点の構成から生成されるため、構成を変更した際は再度スクリプトを実行してください。

## テストと検証

規則に反する定義が止まること、各ユーザーに自身の利用目的から導出されるコンポーネントのみが適用されることは、[tests/](../../tests/) の flake check で確かめます。

Flake check の `elements-alone` は、全コンポーネントについて「ホストの先頭ユーザーがそのコンポーネント1つのみを選択した状態でも plan が作れるか」を単体検証します（ホストおよびホスト固有値には、既存の対象ホストの設定が流用されます）。プラットフォームの事実（`needs`）の書き漏れは、この検証で検出されます。参照・寄与の相手の書き漏れは、どの plan でも評価が止めます（※複数コンポーネントが同一オプション値に書き込んで衝突するケースは検出対象外です）。

Nix による評価とビルドはリモートで行います。`nixos-spin713` では `scripts/check.sh` を実行せず、[検証ガイド](validation.md) に従って作業ツリーを検証先へコピーしてください。

## 選ばれたコンポーネントを JSON で確認する

`planHost` は、ユーザーごとに選ばれた具体化（`selected`）、その理由（`reasons`）、DSL の要求（`requirements`）を返します。設定値は含みません（設定値は `why`、`explain`、`graph` が評価した構成から表示します）。

```sh
nix eval --json --impure --expr '
  let f = builtins.getFlake (toString ./.);
  in ((import ./lib/configurations.nix { inherit (f) inputs; }).purposesOn.x86_64-linux.planHost "nixos-desktop").users.pomu.selected
'
```
