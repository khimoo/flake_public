# ホストとユーザープロファイルの境界

使い方: [ユーザー管理](../howtouse/users.md) / [検証](../howtouse/validation.md)
実装: [factory](../../lib/configurations.nix) / [持ち主の値](../../hosts/owner.nix)

## 責務

[hosts/](../../hosts/) の各ディレクトリの `default.nix` をマシンの正本とし、`kind` が `nixos` なら `nixosHosts`、`home` なら `homeHosts` に構成を作る。factory は system とユーザーを読み、[lib/configurations.nix](../../lib/configurations.nix) が作る plan を NixOS と Home Manager に渡す。共通引数とユーザーごとの値は[設定の適用範囲](purpose-config.md)に従って渡す。

ホストの `machine` がハードウェアプロファイルを、各ユーザーの `purposes` がユーザーごとの利用目的を選び、ホストが `props` に挙げた [props/](../../props/) の DSL ファイルの十分条件をたどって有効なコンポーネントが決まり、規則が名指す Nix ファイルが設定を生成する。ホストを動かす `machine_*` は共通のコンポーネントを `requires` で参照し、生成済み `hardware.nix` を import する。値をホストのファイル、処理をコンポーネントに分けることで、選択と実装を二重管理しない（[purpose-config.md](purpose-config.md)）。

リポジトリの持ち主の Git identity、秘密の配置先、エージェント設定の場所は `hosts/owner.nix` に置く。値を使うコンポーネントが `purposes` から入ったユーザーの Home Manager にだけ反映し、同じホストの別のユーザーには渡さない。NixOS にはユーザーごとの評価結果を合わせ、`home_manager = false` の人にはホーム構成を作らない。

## 機能の実装をたどる

ハードウェアプロファイルと利用目的からDSL の規則の右辺をたどる。GUI アプリの基本は `gui`、Niri のセッションは `desktop`、日本語入力は `japanese_input` にある。WSLg は `gui` だけを選べるため、ローカルのログイン画面やコンポジタを導入せずにアプリを使える。セッションとユーザー設定の境界は [Niri の設計](niri.md) を参照する。

Neovim の道具と生成する Lua は `nvim_<名前>` のコンポーネントが機能ごとに持つ（[設計](neovim/features.md)）。Neovim の設定ディレクトリは `dotfiles-mode` 経由の symlink なので、生成するファイルは XDG data 配下に置く。Kitty は Home Manager の等幅フォントの先頭を使う。

## ホストによる違いを受け持つ場所

ホストによって動きが変わるものは、次の順で扱う。

1. ホストを見分けなくても、全ホストで同じ設定のまま動く手段を探す。クリップボードは OS ごとの道具をやめて OSC 52 にした。`alook-open` は LAN と tailnet の両方の接続名を受け取り、つながるほうを使う。
2. 物理的な差で動かないものは、プラットフォームの事実を、そのコンポーネントの十分条件（`assume()`）に挙げて表す。そのコンポーネントを使うかどうかは、ユーザーがホストごとに選ぶ利用目的で決める（[purpose-config.md](purpose-config.md)）。KVM、GPU、データ用ディスクの有無がこれにあたる。
3. どのホストが引き受けるかの違いは、自分用サーバとクライアントに分ける（[purpose-config.md](purpose-config.md)）。
4. パッケージ、スクリプト、コンポーネント定義の中で、ホストを判定して分岐しない。ホスト名やユーザーの名前を調べることも、プラットフォームの事実にあたる条件を実行時に調べて黙って処理を変えることも含む。

1 を先に置くのは、ホストの差がコンポーネントにもホストのファイルにも現れなくなり、利用目的とホストの組み合わせを人が管理せずに済むからだ。

4 を禁じるのは、判定をパッケージやスクリプトに移すと、[設定の適用範囲と保証](purpose-config.md) の対象から外れるからだ。規則は実行時の依存を保証しないので、構成の評価は食い違いを止められず、実機で動かして初めて分かる。コンポーネント定義の中で値を見て分岐する形をやめても、同じ分岐をスクリプトに書けば、検査できない場所へ移っただけになる。

1 の手段が、接続できないときに処理を飛ばすこと（Quaderno の取り込みなど）は 4 にあたらない。ホストを見分けているのではなく、どのホストでも同じ条件で同じ動きをする。

代償として、1 の手段が見つからないものは、2 か 3 のためにプラットフォームの事実やコンポーネントが増える。物理的な差と、どのホストが引き受けるかの決定は、パッケージを工夫しても消えないので、1 に押し込まない。

## 制約

clone の宛先と秘密の復号先はホーム配下に限定し、重複する宛先をコンポーネントの `fail` で拒否する。エージェント設定の URL には checkout の場所も必要になる。

checkout の場所はホームからの相対パス `flake_root` とし、`checkout.root` が絶対パスを公開する。mutable checkout と秘密のパスの検査は設定ミスを防ぐもので、symlink や OS 権限を検証するセキュリティ境界ではない。

## 利用目的ごとの OS とホームの選択

[music_production.home.nix](../../props/media/music_production.home.nix) は musnix・JACK・低レイテンシー設定と音楽アプリを選び、利用目的 `make_music` を選んだユーザーを audio グループに入れる。`call_audio` とともに `pipewire` を依存に含める。musnix の import も音楽制作を選んだホストだけに入る。

[ホストの設定](../../props/windows/windows_vm.nixos.nix) で libvirt・OVMF とネットワークの自動起動を設定し、[ユーザー別の設定](../../props/windows/windows_vm.user.nix) で`windows_vm` が有効なユーザー（`write_doc_with_windows` か `work_ss` を選んだユーザー）を libvirtd グループに入れる。VM のディスクの置き場所として、`requires` の `windows_vm_images` が、`windows_vm_images_subvolume` の subvol を `/var/lib/libvirt/images` にマウントする。VM を開くランチャーは `windows_vm_gui` が作り、その規則が `windows_vm` と `gui` を含める。ランチャーは `windows_vm` の公開値（`windows_vm_domain`）を読むので、利用目的は `windows_vm_gui` を選ぶ（`write_doc_with_windows` と `connect_to_ss`）。

## OS との接点

SSH の IdentityFile は `~/.ssh/` を使い、全ユーザーへ最初のユーザーの絶対パスを配らない。接続先のユーザー名は、接続先のホストでログインを受け付ける持ち主のアカウント（`personal_files`）から作る。LAN 鍵は、ほかのホストへ ssh で接続するコンポーネントが `lan_ssh_key` を通して要求したユーザーにだけ配る。

例外は常設のリモートビルドで、nix-daemon（root）が、`remote_build` が有効なユーザーの `id_lan` を絶対パスで読む（[remote-build.md](remote-build.md)）。`--build-host` は root を使わず、実行ユーザーのまま SSH する。

## /etc/nixos のリンク

NixOS ホストでは、`/etc/nixos` を `etc_nixos_link` を選んだユーザーの `checkout.root` へのシンボリックリンクとして設定する（[etc_nixos_link.user.nix](../../props/system/etc_nixos_link.user.nix) 参照）。`--flake` を指定しない `nixos-rebuild` は `/etc/nixos/flake.nix` を探し、シンボリックリンクであれば解決先のディレクトリを Flake とみなして、現在のホスト名と同名の `nixosConfigurations` を適用する（nixpkgs 26.11 の nixos-rebuild-ng、`nixos_rebuild/models.py` の `Flake.from_arg` および `Flake.parse` による挙動）。そのため、初回のみ `--flake <参照>#<構成名>` で適用しておけば、以降は `sudo nixos-rebuild switch` だけで済むようになる。

`flake.nix` のみリンクする形でも `nixos-rebuild` は動作する（`nixos-rebuild` が `flake.nix` のリンク先から親ディレクトリを特定するため）。しかし、ディレクトリごとリンクしているのは、`/etc/nixos` を Flake 参照として `nix` コマンドに直接渡せるようにするためである。`flake.nix` のみリンクした場合、Nix は `/etc/nixos` を Flake のルートとして store にコピーしようとするが、リンク先の絶対パスは store 内に存在しないため評価に失敗してしまう。また、インストール時に生成される `configuration.nix` や `hardware-configuration.nix` は残さない。本構成ではこれらを使用せず、ハードウェア固有の設定は `hosts/<ホスト>/hardware.nix` に配置する。

この設定は `systemd.tmpfiles.rules` の `L+` ルールとして定義されており、起動時および switch 時に適用される。systemd 260.4 においては以下の挙動を確認している。既存の `/etc/nixos` がディレクトリの場合は中身ごと削除してシンボリックリンクに置き換える。ディレクトリ内にシンボリックリンク（手動で張った `flake.nix` のリンクなど）がある場合はリンクのみを削除し、リンク先の実体（チェックアウト先）は保持する。また、リンク先が変更された場合は自動で張り直され、変更がない状態で再度ルールが適用されても影響はない。

チェックアウトが存在しない間はリンク切れの状態となる。このとき `--flake` なしで `nixos-rebuild` を実行すると、`/etc/nixos/flake.nix` が見つからないため従来の構成ファイルを探索しようとする。しかし、本構成の Nix 検索パスには `nixos-config` が含まれていないため、`file 'nixos-config' was not found in the Nix search path` というエラーで停止し、何も適用されないようになっている。

`etc_nixos_link` を選ぶユーザーがいないホストには、`/etc/nixos` のリンクのルールを配置しない。また、ホスト名と構成名を一致させない運用にする場合は、この仕組みを見直す必要がある。

## 外部状態と検証

Nix評価はcheckoutの実在やage鍵を要求しない。秘密鍵の復元はactivation、初回のcloneは `clone-repos` で実施し、switchにネットワークからの取得を含めない。秘密の通常のファイルはswitchのたびに暗号文の内容とmodeに揃え、手で変更したものも戻す。配置したパスを記録し、宣言から外した通常のファイルは削除する。既存cloneもpullせず、更新は `pull-repos` に分ける。

activation を変更するときは、対応 OS、dry-run、再実行、中断・失敗後の回復を扱う。途中の結果を完了済みと判定しない。

live symlink（エージェント設定、および [Dev モード](../howtouse/dotfiles-mode.md) ON 中の各設定）の内容はNix世代のロールバックでは戻らない。Gitで内容を復元する。

検証は実際のfactoryで複数ユーザーを生成し、他人の鍵・private repo・Git identityが漏れないこと、OS制約と不正設定の拒否を確認する。NixOS本体・Home Manager全構成の評価と、実機でのactivationを区別して報告する。

## ファイルの置き場所

一つの機能に属するものは、その機能の規則を書いた DSL ファイルのディレクトリ（`props/<分野>/`、`props/desktop/niri/` など）に置く。規則が `unsafe` で名指す入口、入口が読むスクリプト・設定ファイル・パッケージ定義・モジュール、その機能だけのテスト（`tests/`）が並ぶ。機能を調べるときは一つのディレクトリで実装とテストを読め、機能を外すときはディレクトリの中身を一緒に消せる。入口は補助のファイルを相対パスで読む。ほかの機能と共有する設定は、ファイルの import ではなく DSL の規則（共有する命題）で表す。

Nix store に配置する内容とテストは分ける。`pkgs.callPackage ./hhkb-bt-audio { }` のようにディレクトリごと store に入るパッケージ定義にはテストを置かず、テストは機能の `tests/` から参照する（`../tests/hhkb-bt-audio.py`）。

機能の外には、次のものを置く。

| 配置 | 置くもの |
|---|---|
| `projects/<名前>/` | 単独で使える自作ソフトウェア（[README の方針](../../README.md#自作ソフトウェアはいつ独立させるか)）。各ディレクトリは `callPackage` で呼べる `default.nix`、使い方の README、そのプログラムだけのテストを持ち、flake_public のほかのファイルを参照しない。個人の値、マシン固有のパス、住人の顔ぶれのような選択、どのホストでどう動かすかは `props/` に置き、パッケージの引数、コマンドの引数、環境変数で渡す |
| `overlays/` | nixpkgs のパッケージの差し替えと互換性パッチ。パッチを外せる条件を記録する |
| `lib/` | すべてのホストの組み立てに使う処理（`mkSystem` / `mkHome`、[purposes の結果の振り分け](../../lib/configurations.nix)） |
| `tests/` | 一つの機能に属さない検査と、テストの共通部分。複数ユーザーの分離と不正な設定の拒否（`invariants.nix`）、DSL とモジュールの境界（`adapter.nix`）、文書・コマンド・プロジェクト・複数のプロジェクトの組み合わせ（GPU Queue と PLaMo Translate の翻訳など）・overlay のパッチ（`repository.nix`） |
| `scripts/` | リポジトリを扱うコマンド（`check.sh`、`purposes.sh`、文書の検査）と、CI とキャッシュ配布（`scripts/ci/`） |
| `devShells/` | flake の開発環境 |

`scripts/ci/` の `flake-deploy.py` は、`deploy_from_cache` が実機に入れるクライアントだが、CI の公開側（`publish-cache.sh`、`promote-cache.sh`）と同じ公開形式を読み、同じ `gcs-object.py` を使う。公開側とクライアントを同時に変えられるように、キャッシュ配布を一か所にまとめている。

## 共通文書と作業の入口

人とエージェントは [文書整備](../howtouse/documentation.md) と [検証ガイド](../howtouse/validation.md)、既存のコマンドを共通に使う。Claude Code の `/workflow` は文書整備の入口であり、別の規約や検証方針を持たない。常時読む指示は入口と安全境界に絞り、詳細は対象文書で扱う。
