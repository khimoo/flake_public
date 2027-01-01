# ホストとユーザープロファイルの境界

使い方: [ユーザー管理](../howtouse/users.md) / [検証](../howtouse/validation.md)
実装: [flake.nix](../../flake.nix) / [hosts/configurations.nix](../../hosts/configurations.nix) / [hosts/common.nix](../../hosts/common.nix) / [持ち主の値](../../hosts/owner.nix)

## 責務

[hosts/](../../hosts/) の各ディレクトリの `default.nix` をマシンの値の正本とし、通常の NixOS モジュールとして `nixosConfigurations` を作ります（`networking.hostName`、`system.stateVersion`、`users.users` などの標準のオプション）。利用目的の選択は [hosts/purposes.dsl](../../hosts/purposes.dsl)、機械ごとの事実は [hosts/facts.dsl](../../hosts/facts.dsl) に置き、[flake.nix](../../flake.nix) が [props/](../../props/) と一緒に purposes でコンパイルします。得られた plan（`plan.nixos`）を、[hosts/configurations.nix](../../hosts/configurations.nix) が `hosts/common.nix` とホストの `default.nix` とともに NixOS 構成へ渡します。ユーザーごとの値はホストのファイルに[設定の適用範囲](purpose-config.md)に従って書きます。

[hosts/purposes.dsl](../../hosts/purposes.dsl) の `select` が機械と各ユーザーの利用目的を選ぶ。[props/](../../props/) の DSL ファイルの十分条件をたどって有効なコンポーネントが決まり、規則の要求と、規則が `unsafe` で import する Nix ファイルが設定を生成する。利用目的によらず入るのは、ホストのファイルに挙げる `hardware.nix`、[hosts/common.nix](../../hosts/common.nix) が全ホストに入れるもの（Home Manager の統合、overlay、[起動順序の検査](disk-tiering.md#マウントの起動順序の循環は-toplevel-のビルドで止める)、持ち主の option）、ホストごとの assertion だけである。会社 PC は `isolation.nix` も挙げる。運用の方針と権限は規則にして選ぶ（[分担](purpose-config.md#利用目的とホストのモジュールの分担)）。値をホストのファイル、選択と事実を `hosts/purposes.dsl`、処理をコンポーネントに分けることで、選択と実装を二重管理しない（[purpose-config.md](purpose-config.md)）。

リポジトリの持ち主の Git identity、秘密の配置先、エージェント設定の場所は `hosts/owner.nix` に置く。値は `local.owner` option（[hosts/owner-options.nix](../../hosts/owner-options.nix) が宣言し、既定が `hosts/owner.nix` の値）として、[hosts/common.nix](../../hosts/common.nix) の sharedModules で管理される全アカウントのホームまで届き、値を使うコンポーネントが選ばれたユーザーのホームにだけ反映し、同じホストの別のユーザーには渡さない。持ち主の Git identity を使うのは `git_identity` を選んだユーザーで、ほかの人の名前とメールはその人の Home Manager の設定に書く。Home Manager の管理外のユーザーにはホーム構成を作らず、ホストの assertion（`!(config.home-manager.users ? <name>)`）が選ばれた規則によるホームの構成を評価時に止めます。その人は[自分の flake](../howtouse/users.md#自分の-flake-でホームを管理する)でホームを管理できます。

## 機能の実装をたどる

利用目的から DSL の規則の右辺をたどる。個人用 PC のシステム側の土台は `personal_pc` にあり、[hosts/purposes.dsl](../../hosts/purposes.dsl) の `select` で選ぶ。GUI アプリの基本は `gui`、Niri のセッションは `desktop`、日本語入力は `japanese_input` にある。WSLg は `gui` だけを選べるため、ローカルのログイン画面やコンポジタを導入せずにアプリを使える。セッションとユーザー設定の境界は [Niri の設計](niri.md) を参照する。

Neovim の spec、道具、Lua に渡す値は、機能のコンポーネントが持つ（[設計](neovim/features.md)）。Neovim の設定ディレクトリは `dotfiles-mode` 経由の symlink なので、生成するファイルは XDG data 配下に置く。Kitty は Home Manager の等幅フォントの先頭を使う。

## ホストによる違いを受け持つ場所

ホストによって動きが変わるものは、次の順で扱う。

1. ホストを見分けなくても、全ホストで同じ設定のまま動く手段を探す。クリップボードは OS ごとの道具をやめて OSC 52 にした。`alook-open` は LAN と tailnet の両方の接続名を受け取り、つながるほうを使う。
2. 物理的な差で動かないもの（KVM、GPU、センサーなど）は、ユーザーがその機械で動く利用目的だけを選ぶ。機械ごとに違う値（データ用ディスクのデバイスなど）はホストのファイルに書き、使う場所で読む（[purpose-config.md](purpose-config.md#利用目的とホストのモジュールの分担)）。
3. どのホストが引き受けるかの違いは、自分用サーバとクライアントに分ける（[purpose-config.md](purpose-config.md)）。
4. パッケージ、スクリプト、コンポーネント定義の中で、ホストを判定して分岐しない。ホスト名やユーザーの名前を調べることも、機械の条件を実行時に調べて黙って処理を変えることも含む。

1 を先に置くのは、ホストの差がコンポーネントにもホストのファイルにも現れなくなり、利用目的とホストの組み合わせを人が管理せずに済むからだ。

4 を禁じるのは、判定をパッケージやスクリプトに移すと、[設定の適用範囲と保証](purpose-config.md) の対象から外れるからだ。規則は実行時の依存を保証しないので、構成の評価は食い違いを止められず、実機で動かして初めて分かる。コンポーネント定義の中で値を見て分岐する形をやめても、同じ分岐をスクリプトに書けば、検査できない場所へ移っただけになる。

1 の手段が、接続できないときに処理を飛ばすこと（Quaderno の取り込みなど）や、書き込み先が違うときに止まること（Minecraft のバックアップなど）は 4 にあたらない。ホストを見分けているのではなく、どのホストでも同じ条件で同じ動きをする。

代償として、1 の手段が見つからないものは、2 か 3 のために利用目的やコンポーネントが増える。物理的な差と、どのホストが引き受けるかの決定は、パッケージを工夫しても消えないので、1 に押し込まない。

## 制約

clone の宛先と秘密の復号先はホーム配下に限定し、重複する宛先をコンポーネントの `fail` で拒否する。エージェント設定の URL には checkout の場所も必要になる。

checkout の場所は既定でホームからの相対パス `sagyo/flake_public`（[props/editor/checkout.nix](../../props/editor/checkout.nix)）とし、`checkout.root` が絶対パスを公開する。mutable checkout と秘密のパスの検査は設定ミスを防ぐもので、symlink や OS 権限を検証するセキュリティ境界ではない。

## 利用目的ごとの OS とホームの選択

[音楽制作の規則](../../props/media/music.dsl) が選ばれると、[NixOS](../../props/media/music_production.nixos.nix) が musnix と低レイテンシー設定を読み込む。選んだ人は `account.extraGroups(m, u)` の要求で audio グループに入り、[Home Manager](../../props/media/music_production.home.nix) はその人のホームに JACK 対応の音楽アプリを入れる。

[Windows VM の規則](../../props/windows/windows.dsl) では、`windows_vm` が選ばれたときだけ [NixOS](../../props/windows/windows_vm.nixos.nix) が libvirtd と USB リダイレクトの土台を読み込む。デスクトップでは、ホストのファイルが [win11.nix](../../hosts/nixos-desktop/win11.nix) を読み込み、こちらが仮想マシンの永続定義を管理する。土台モジュールだけでは VM は定義されない。

`windows_vm_images` は VM 用の subvolume を `/var/lib/libvirt/images` にマウントする。`windows_vm` を選んだ人は、`account.extraGroups(m, u)` の要求で libvirtd グループに入る。`write_doc_with_windows` と `connect_to_ss` は `windows_vm_gui` を通じて VM と GUI を選び、[ランチャー](../../props/windows/windows_vm_gui.home.nix) に渡される `hosts/facts.dsl` の `windows_vm_domain` を読む。

## OS との接点

SSH の IdentityFile は `~/.ssh/` を使い、全ユーザーへ最初のユーザーの絶対パスを配らない。接続先のホストとログイン名は [ssh.dsl](../../props/network/ssh.dsl) の `ssh_route(client, cu, server, su)` が結び、接続先には `ssh_server` と `authorize_lan_key` を、接続元には [ssh_host.nixos.nix](../../props/network/ssh_host.nixos.nix) の Host ブロックと `lan_ssh_key` を入れる。LAN 鍵は、`ssh_route` や `lan_ssh_key` が要求したユーザーにだけ配る。

例外は常設のリモートビルドで、nix-daemon（root）が、`remote_build` が有効なユーザーの `id_lan` を絶対パスで読む（[remote-build.md](remote-build.md)）。`--build-host` は root を使わず、実行ユーザーのまま SSH する。

## /etc/nixos のリンク

NixOS ホストでは、`/etc/nixos` を `etc_nixos_link` を選んだユーザーの `checkout.root` へのシンボリックリンクとして設定する（[etc_nixos_link.user.nix](../../props/system/etc_nixos_link.user.nix) 参照）。`--flake` を指定しない `nixos-rebuild` は `/etc/nixos/flake.nix` を探し、シンボリックリンクであれば解決先のディレクトリを Flake とみなして、現在のホスト名と同名の `nixosConfigurations` を適用する（nixpkgs 26.11 の nixos-rebuild-ng、`nixos_rebuild/models.py` の `Flake.from_arg` および `Flake.parse` による挙動）。そのため、初回のみ `--flake <参照>#<構成名>` で適用しておけば、以降は `sudo nixos-rebuild switch` だけで済むようになる。

`flake.nix` のみリンクする形でも `nixos-rebuild` は動作する（`nixos-rebuild` が `flake.nix` のリンク先から親ディレクトリを特定するため）。しかし、ディレクトリごとリンクしているのは、`/etc/nixos` を Flake 参照として `nix` コマンドに直接渡せるようにするためである。`flake.nix` のみリンクした場合、Nix は `/etc/nixos` を Flake のルートとして store にコピーしようとするが、リンク先の絶対パスは store 内に存在しないため評価に失敗してしまう。また、インストール時に生成される `configuration.nix` や `hardware-configuration.nix` は残さない。本構成ではこれらを使用せず、ブートローダーを含む機械と platform の設定は `hosts/<ホスト>/hardware.nix` に配置する。

この設定は `systemd.tmpfiles.rules` の `L+` ルールとして定義されており、起動時および switch 時に適用される。systemd 260.4 においては以下の挙動を確認している。既存の `/etc/nixos` がディレクトリの場合は中身ごと削除してシンボリックリンクに置き換える。ディレクトリ内にシンボリックリンク（手動で張った `flake.nix` のリンクなど）がある場合はリンクのみを削除し、リンク先の実体（チェックアウト先）は保持する。また、リンク先が変更された場合は自動で張り直され、変更がない状態で再度ルールが適用されても影響はない。

チェックアウトが存在しない間はリンク切れの状態となる。このとき `--flake` なしで `nixos-rebuild` を実行すると、`/etc/nixos/flake.nix` が見つからないため従来の構成ファイルを探索しようとする。しかし、本構成の Nix 検索パスには `nixos-config` が含まれていないため、`file 'nixos-config' was not found in the Nix search path` というエラーで停止し、何も適用されないようになっている。

`etc_nixos_link` を選ぶユーザーがいないホストには、`/etc/nixos` のリンクのルールを配置しない。また、ホスト名と構成名を一致させない運用にする場合は、この仕組みを見直す必要がある。

## 外部状態と検証

Nix評価はcheckoutの実在やage鍵を要求しない。秘密鍵の復元はactivation、初回のcloneは `clone-repos` で実施し、switchにネットワークからの取得を含めない。秘密の通常のファイルはswitchのたびに暗号文の内容とmodeに揃え、手で変更したものも戻す。配置したパスを記録し、宣言から外した通常のファイルは削除する。既存cloneもpullせず、更新は `pull-repos` に分ける。

activation を変更するときは、対応 OS、dry-run、再実行、中断・失敗後の回復を扱う。途中の結果を完了済みと判定しない。

live symlink（エージェント設定、および [Dev モード](../howtouse/dotfiles-mode.md) ON 中の各設定）の内容はNix世代のロールバックでは戻らない。Gitで内容を復元する。

検証は実際のホストと複数ユーザーの fixture（[tests/](../../tests/)）で生成し、他人の鍵・private repo・Git identityが漏れないこと、OS制約と不正設定の拒否を確認する。NixOS本体・Home Manager全構成の評価と、実機でのactivationを区別して報告する。

## ファイルの置き場所

一つの機能に属するものは、その機能の規則を書いた DSL ファイルのディレクトリ（`props/<分野>/`、`props/desktop/niri/` など）に置く。規則が `unsafe` で import する入口、入口が読むスクリプト・設定ファイル・パッケージ定義・モジュール、その機能だけのテスト（`tests/`）が並ぶ。機能を調べるときは一つのディレクトリで実装とテストを読め、機能を外すときはディレクトリの中身を一緒に消せる。入口は補助のファイルを相対パスで読む。読めるのは [`from` に含まれるファイル](purpose-config.md#from-が読む範囲)だけである。ほかの機能と共有する設定は、ファイルの import ではなく DSL の規則（共有する命題）で表す。

機能がほかのアプリの設定を必要とするときも、設定は機能のディレクトリに置き、そのアプリが用意した寄与口へ渡す。受け手のディレクトリに機能のファイルを置いたり、受け手の設定で機能の有無を判定したりしない。寄与口は、`local.<アプリ>.<機能の名前>`（[local.neovim](neovim/features.md)、`local.niri_config` など）、寄与を合成する NixOS と Home Manager の option（`services.keyd.keyboards`、`programs.lazygit.settings` など）、決まったディレクトリの読み込み（[kitty](kitty.md#設定の置き方)）のどれかである。寄与する規則は、受け手の規則を DSL の右辺に直接挙げる。2 つのアプリの両方に依存する設定は、両方を右辺に挙げた規則にする（`lazygit_neovim`、`niri_japanese_input`）。

Nix store に配置する内容とテストは分ける。`pkgs.callPackage ./hhkb-bt-audio { }` のようにディレクトリごと store に入るパッケージ定義にはテストを置かず、テストは機能の `tests/` から参照する（`../tests/hhkb-bt-audio.py`）。

機能の外には、次のものを置く。

| 配置 | 置くもの |
|---|---|
| `projects/<名前>/` | 単独で使える自作ソフトウェア（[README の方針](../../README.md#自作ソフトウェアはいつ独立させるか)）。各ディレクトリは `callPackage` で呼べる `default.nix`、使い方の README、そのプログラムだけのテストを持ち、flake_public のほかのファイルを参照しない。個人の値、マシン固有のパス、住人の顔ぶれのような選択、どのホストでどう動かすかは `props/` に置き、パッケージの引数、コマンドの引数、環境変数で渡す |
| `overlays/` | nixpkgs のパッケージの差し替えと互換性パッチ。パッチを外せる条件を記録する |
| `lib/` | 起動順序の検査（[systemd-ordering.nix](../../lib/systemd-ordering.nix)） |
| `tests/` | 一つの機能に属さない検査と、テストの共通部分。複数ユーザーの分離と不正な設定の拒否（`invariants.nix`、`rejections.nix` と架空のホスト `hosts/`）、文書・コマンド・プロジェクト・overlay のパッチ（`repository.nix`） |
| `scripts/` | リポジトリを扱うコマンド（`check.sh`、文書の検査）と、CI とキャッシュ配布（`scripts/ci/`） |
| `devShells/` | flake の開発環境 |

`scripts/ci/` の `flake-deploy.py` は、`deploy_from_cache` が実機に入れるクライアントだが、CI の公開側（`publish-cache.sh`、`promote-cache.sh`）と同じ公開形式を読み、同じ `gcs-object.py` を使う。公開側とクライアントを同時に変えられるように、キャッシュ配布を一か所にまとめている。

## 共通文書と作業の入口

人とエージェントは [文書整備](../howtouse/documentation.md) と [検証ガイド](../howtouse/validation.md)、既存のコマンドを共通に使う。Claude Code の `/workflow` は文書整備の入口であり、別の規約や検証方針を持たない。常時読む指示は入口と安全境界に絞り、詳細は対象文書で扱う。
