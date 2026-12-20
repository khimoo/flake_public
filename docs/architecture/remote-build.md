# リモートビルドの設計

使い方: [リモートビルド](../howtouse/remote-build.md)
実装: [remote_build.nixos.nix](../../props/system/remote_build.nixos.nix)、[remote_build.user.nix](../../props/system/remote_build.user.nix)、[cargo-remote-run.sh](../../props/development/cargo-remote-run.sh)

マシン間 SSH の鍵とホスト鍵の扱いは [machine-ssh.md](./machine-ssh.md) にある。この文書は、ビルドを別のホストで行うための判断だけを扱う。

## 常設の `nix.buildMachines` を主にし、`--build-host` は補助にする

`nix develop` や direnv のビルドを別のホストで行わせる手段は、nix-daemon のビルダー（`builders` 設定）しかない。
`--build-host` は `nixos-rebuild` にしか使えないので、`remote_build` を選んだユーザーのいないホスト向けに残している。

## 接続先は tailnet の接続名（`desktop-ts`）にする

`hostName` は `connect_ssh` が生成する `<短縮名>-ts` にした。
自宅 LAN の内外で同じ経路で接続でき、ビルダー 1 台につきエントリが 1 つで済む。

退けた案と理由:

- `.local` の接続名: LAN の外で名前が引けない
- `.local` と `-ts` の両方をエントリにする: Nix が二つを別のマシンとして数え、同じデスクトップに `maxJobs` の 2 倍のビルドを送る。出先ではコマンドのたびに `.local` への接続失敗も表示される
- MagicDNS 名の `nixos-desktop`: `connect_ssh` の `Host desktop nixos-desktop nixos-desktop.local` ブロックに一致し、`HostName nixos-desktop.local`（mDNS）に書き換わる

代償として、自宅 LAN の中でも常設ビルダーは tailscaled に依存する。

接続名は `connect_ssh` が組み立て、`remote_build` は [find_home_server.nix](../../props/network/find_home_server.nix) から同じ名前を受け取る。
`tests/default.nix` の module contracts が両者の一致を確かめるので、片方の規則だけを変えると検査で失敗する。

## 鍵はユーザーの `id_lan` を絶対パスで読む

SSH するのは nix-daemon（root）で、root は `id_lan` を持たない。
そこで `remote_build` が、ユーザーごとに、`lan_ssh_key` が公開する鍵のパス（`~/.ssh/id_lan` の絶対パス）を `sshKey` に渡す。`remote_build` は `find_home_server` を通して `lan_ssh_key` を入れるので、`remote_build` が有効なユーザーには必ず鍵がある。ユーザーが複数いると、同じ接続先の項目が鍵ごとに並ぶ。
root 専用の鍵にする案は退けた。秘密を置く処理はユーザーの権限で動くので root の場所には置けず、ホストごとに鍵を手で作ることになる。
[machine-ssh.md](./machine-ssh.md) の「他ユーザーの絶対パスを共有しない」の例外になる。

- パスは `/etc/nix/machines` に書かれ、読むのは nix-daemon だけ。root はもともと全ファイルを読めるので、鍵の露出は増えない
- spin713 の `/home` はルートと同じ ext4 パーティションにあり、ログイン前でも読める
- ラップトップの全ユーザーのビルドが `pomu` としてデスクトップに送られる。spin713 のユーザーは `pomu` だけなので許容している

## デスクトップに届かないときの Nix の動作

Nix 2.31.5（`cc38c0c5`）のソースと、2026-09-24 の spin713 での観測で確かめた挙動:

- ストアか binary cache にあるパスはビルドしないので、SSH もしない
- 接続に失敗したビルダーは、同じビルド要求（`nix build` なら 1 コマンド）の中では選ばれなくなる。待ちは 1 回で済む（`src/nix/build-remote/build-remote.cc`）
- 使えるビルダーがないとき、`max-jobs` が 1 以上なら手元でビルドし、0 なら失敗する
- `preferLocalBuild` の derivation は、`max-jobs` が 0 でなければ手元でビルドし、0 ならビルダーでビルドされる。`max-jobs` の説明文は「常に手元でビルドする」としているが、ソース（`derivation-building-goal.cc` の `willBuildLocally(...) && maxBuildJobs != 0`）と観測はそうなっていない
- Nix の `connect-timeout` は binary cache の HTTP 用の設定で、ssh には渡らない

そのため、待ち時間の上限は ssh の `ConnectTimeout 10`（`connect_ssh`）で決めている。
指定しないと、SYN が黙って捨てられる経路では TCP の再送が尽きるまで約 2 分待つ。
この設定は人が打つ `ssh` にも適用される。

## spin713 では手元でビルドしない（`max-jobs = 0`）

ホストの `local_builds = false` で、spin713 の `nix.settings.max-jobs` を 0 にしている。理由は二つある。

- spin713 は 4 スレッド、メモリ 7 GiB、`/nix` が SD カードで、重い処理を手元で始めると応答しなくなる。2026-09-24 には `scripts/check.sh` の実行中に約 2 時間固まり、電源を切った。評価とビルドのどちらが原因かは切り分けていない
- 手元のビルドへの切り替えは `cannot build on` の一行が出るだけで、エージェントが見落とすと気づかない。失敗させれば、エージェントが手元で実行してよいかを判断できる（[agent-config.md](./agent-config.md#マシン固有の指示はシステム層に置く)）

代償:

- 出先で tailnet に入れないと、ビルドが要るコマンドは失敗する
- `writeText` のような小さな derivation もデスクトップでビルドされ、SSH と転送の分だけ遅くなる
- デスクトップのスロット（32）が埋まると、あふれた分は手元でビルドせずに空きを待つ
- IFD のビルドはデスクトップで行われるが、評価そのものは手元で走る。重い評価はこの設定では防げないので、エージェントへの指示で扱う

`local_builds` の既定は true にした。非力なホストだけが選ぶ設定だからだ。

## 任せる先は `find_home_server` が求め、ジョブ数と feature は `remote_build.user.nix` に置く

任せる先は、`expose_services` と `serve_builds` を選んだユーザーのいるホストで、`find_home_server` が `selections` から求める。ログインするのは、そのホストで `serve_builds` が有効なユーザーになる。
任せる側のホストのファイルに `build_host` を書く案は退けた。ビルドを引き受けるかどうかは引き受ける側のユーザーの利用目的で決まるので、同じ事実を任せる側にも書くと、食い違っても 構成の評価が止められない。

`maxJobs` は `remote_build.user.nix` に 32 と定数で書いた。
NixOS の `nix.buildMachines` の `maxJobs` の説明（`nixos/modules/config/nix-remote-build.nix`）に「The build machine will enforce its own limits」とあり、同時に実行する数の上限は、引き受ける側の `nix.settings.max-jobs`（既定の `"auto"` はスレッド数）がかける。
任せる側の値は割り振りの目安なので、多めにした。既定値の 1 のままだと、1 つずつしか送らない。

`supportedFeatures` のうち `benchmark` と `big-parallel` は定数にし、`kvm` と `nixos-test` は引き受ける側のホストが `serve_kvm_builds` も持つときだけ加える。
`big-parallel` を載せないと、LLVM のようにそれを要求する derivation はビルダーでビルドされない。

引き受ける側のホストのファイルに `builder` の値を置き、任せる側が読む案は退けた。
引き受ける側のコンポーネントはその値を読まないので、引き受ける側からは使われていない値に見え、消すと任せる側が壊れる。ビルドを引き受けるかどうかはユーザーの利用目的で決まるのに、値だけがホストに残る。

KVM のないホスト（GCE の E2 インスタンスなど）では `serve_builds` だけを選び、KVM を持つホスト（`nixos-desktop` など）では `serve_kvm_builds` も選ぶ。KVM の有無は評価では確かめないので、`serve_kvm_builds` は `/dev/kvm` のあるホストでだけ選ぶ。残りの 2 つ（`benchmark`、`big-parallel`）は、引き受ける側の設定と機械的には結ばれていない（[purpose-config.md](./purpose-config.md) の「今後の課題」）。

## `builders-use-substitutes = true`

ビルドの入力のうち binary cache にあるものは、デスクトップが cache.nixos.org から直接取る。
無効だとラップトップが tailnet 越しに送ることになり、出先の回線や DERP 経由の経路は cache.nixos.org への経路より遅いことが多い（[tailscale.md](./tailscale.md#出先のリモートビルドでは---use-substitutes-を付ける)）。

## `trusted-users` は、引き受ける側を `serve_builds`、任せる側を `remote_build` が設定する

デスクトップの nix-daemon は、接続してきたユーザーが trusted でないと derivation のビルドを拒否する（`you are not privileged to build input-addressed derivations`）。
引き受ける側では、[`serve_builds` の規則](../../props/system/flake.dsl)の `@user in @system.nix.settings.trusted-users` が、選んだユーザーを `trusted-users` に入れる。
任せる側は、`serve_builds` が有効なユーザーとして接続する（`find_home_server.nix` の値）ので、接続するユーザーと trusted にするユーザーは、同じコンポーネントが入っているかどうかから決まる。

任せる側でも trusted が要る。
デスクトップでビルドした成果物には署名がなく、`--build-host` で取り戻すときも、デスクトップから `--target-host` で送るときも、`nix-copy-closure` はユーザーのまま取り込む（nixos-rebuild-ng 26.11 の `nixos_rebuild/nix.py` の `copy_closure`）。
そこで `remote_build.user.nix` が、そのホストのユーザーを `trusted-users` に入れる。

全ホストで `@wheel` を信頼する設定を全ホスト共通の設定に置く案は退けた。
ビルドのために要る設定がビルドと関係のない場所にあり、`trusted-users` を絞ってもデスクトップの側では何も壊れないように見えて、spin713 の `nixos-rebuild` だけが断られる。

代償として、ビルドを引き受けも任せもしないホスト（会社 PC の WSL）のユーザーは trusted でない。flake の `nixConfig` の `extra-substituters` のように trusted を要る設定は、そのホストでは無視される。

## `--build-host` は `.local` で接続し、`sudo` を付けずに `--sudo` で実行する

`.local`（mDNS）にしたのは、IP が変わっても同じセグメントなら名前が引け、ルーターの DHCP や DNS の設定に手を入れずに済むからだ。
LAN の外では `desktop-ts` を使う。

nixos-rebuild-ng 25.11 のソース（`nixos_rebuild/process.py`、`nixos_rebuild/nix.py`）では、`--sudo` が `sudo` を付けるのはアクティベートのコマンド（`nix-env -p <profile> --set` と `switch-to-configuration`）だけだ。
評価、SSH、転送は呼び出したユーザーのまま動く。
`sudo nixos-rebuild` にすると SSH が root として動き、root は `id_lan` を持たないので失敗する。

`sudo` に `SSH_AUTH_SOCK` を引き継ぐ案は退けた。
`id_lan` は home-manager がファイルとして書き出すだけで agent には登録しないので、ログインのたびに `ssh-add` が要る（2026-09-16 に、agent に `id_lan` がない状態で `Permission denied (publickey)` になるのを確かめた）。

代償として、`passwordless_rebuild` の NOPASSWD は `nixos-rebuild` 本体だけなので、アクティベートでパスワードを聞かれる。
[手順](../howtouse/remote-build.md#パスワードを聞かれずに切り替える)では、ビルドと切り替えを分けて避けている。
1 回のコマンドのままパスワードをなくす案は二つある。`id_lan` を agent に載せて `sudo` の方式に戻す案（root から gcr の agent ソケットを使えるかは確かめていない）と、アクティベートのコマンドを NOPASSWD にする案（パスワードなしで root として動かせるコマンドが増える）だ。

## cargo のビルドは `cargo remote-run` でデスクトップに任せる

`cargo run` は nix-daemon を経由せずに rustc を起動するので、常設のビルダーではビルドされない。
spin713 で Bevy のプロジェクトを `cargo run` すると、4 スレッドで数百のクレートをコンパイルすることになる。
rsync、ssh、`nix copy` を組み合わせた自前のスクリプトで、ビルドだけをデスクトップに任せている。

退けた案と理由:

- Nix パッケージにして `nix run`（crane、`buildRustPackage`）: derivation の中では incremental compilation が使えず、編集のたびに自分のクレートを最初からコンパイルする
- デスクトップに SSH で入って開発する: GUI は [waypipe](../howtouse/tailscale.md#外出先からデスクトップの-gui-アプリを使うwaypipe) で手元に表示して確認する。tailnet 越しの実機での動作は未確認
- sccache-dist: 分散されるのは主に依存クレートで、編集中のクレートとリンクは手元に残る。スケジューラとビルドサーバーの設置も要る
- [cargo-remote](https://github.com/sgeisler/cargo-remote): 同じ方式の既製品だが、既定ブランチの最終コミットが 2021-04-24 で（2026-09-26 に確認）、devShell を手元と揃える仕組みもない

### 手元の devShell をデスクトップへ送る

devShell の中でビルドした実行ファイルの ELF interpreter と RUNPATH は、devShell のストアパスを指す。
デスクトップで flake を評価し直すと、手元と devShell がずれたとき（checkout の版、未コミットの変更）に、持ち帰った実行ファイルが手元にない glibc を探して起動できない。
そこで手元で `nix print-dev-env --profile` を実行して `nix copy` で送り、デスクトップはその出力（bash の rc）を読み込むだけにした。

- `nix copy` に `--no-check-sigs` を付ける。env は手元か常設ビルダーで作った未署名のパスで、付けないと `lacks a signature by a trusted key` で失敗する（2026-09-26 に確認）
- rc はワークスペースの中で読み込む。aquaponics-sim の shellHook は `just --list` を実行し、ホームディレクトリでは `error: no justfile found` になった
- rc の標準出力は捨てる。shellHook の出力が runner の出力に混ざるため
- rc が作る一時ディレクトリ（`NIX_BUILD_TOP`）は終了時に消す。読み込む前に `NIX_BUILD_TOP` を unset し、rc が作ったものだけを消す

### 実行ファイルの選択は `cargo run` に任せる

デスクトップでも `cargo run` を実行し、`--config` で `target.'cfg(all())'.runner` を差し替えて、実行ファイルを動かさずにパスなどを返させる。
`default-run`、cwd のパッケージ、`-p`、`--bin`、`--example` による選択を、cargo と同じに作り直さずに済む。

- cargo は cwd の下にある実行ファイルを相対パスで、それ以外を絶対パスで runner に渡す（cargo 1.91.1 で確認）。スクリプトは両方を扱う
- [cargo の設定の仕様](https://doc.rust-lang.org/cargo/reference/config.html#targetcfgrunner)では、triple の runner は cfg の runner より優先され、cfg の runner が複数当たるとエラーになる。そのため、プロジェクトが runner を設定している構成には対応しない

### そのほかの判断

- rsync で `target/` を除外する。除外したパスは `--delete` でも消えないので、デスクトップの `target/` が残って incremental compilation に使われる。`-a` で mtime を保つ
- 手元の cwd のワークスペースからの相対位置を、デスクトップでも揃える。`cargo run` が選ぶパッケージは cwd で変わるため
- 実行ファイルは debug 情報を残したまま持ち帰る。aquaponics-sim の debug ビルドは 961 MB で、`objcopy --strip-debug` すると 85 MB になるが、panic のバックトレースからファイル名と行番号が消える。転送の速さと手元の容量より、行番号を優先した（2026-09-26 にユーザーが選んだ）
- 持ち帰る前に前回の実行ファイルを消す。rsync は一時ファイルに書いてから置き換えるので、残すと大きな実行ファイル 2 つ分の空きが要る。spin713 の空きが 739 MB のとき、2 回目の転送が `No space left on device` で失敗した
- 手元で実行するとき、`CARGO_MANIFEST_DIR` を手元のパッケージのディレクトリにする。Bevy 0.14.2 はこの変数で asset のルートを決め、設定しないと `target/remote-run/bin/assets` を探して読み込みに失敗する
- `ssh` に端末を割り当てない（`-t` を付けない）。割り当てると標準出力と標準エラー出力が一つになり、runner の出力を分けて読めない。代わりに、Ctrl-C で手元の ssh が終わってもデスクトップのプロセスに SIGHUP が届かない

## 見直す条件

- ラップトップにほかのユーザーを追加するなら、そのユーザーのビルドも `pomu` として送られることを見直す。`sshKey` を root 専用の鍵に分ける案がある
- 出先で DERP 経由になり、手元でビルドするほうが速い場面が続いたら、その場では `--builders '' --max-jobs 4` を付ける。常態化したら、tailnet の経路ごとに有効にする仕組みを考える
- tailnet をやめるなら、`hostName` を `.local` に戻す。出先では常設ビルダーが使えなくなる
- 自分用サーバを別のホストに移したら、`remote_build.user.nix` の `supportedFeatures` を、そのホストの `nix config show system-features` に合わせ直す
- spin713 から任せたビルドでデスクトップの作業が重くなったら、デスクトップの側から公開する nix コマンドのラッパーを整備し、spin713 はそれを使う。今は `idle` で作業に CPU を譲らせているだけで、引き受ける数は絞っていない
- 出先で tailnet に入れない場面が増え、`--max-jobs 4` を付ける手間が目立ったら、spin713 の `local_builds` を true に戻す。エージェントが黙って手元でビルドすることは、エージェントへの指示の側で防ぐ
- `cargo remote-run` で実行ファイルの転送が待ち時間の大半を占めるようになったら（出先の回線など）、持ち帰る前に `objcopy --strip-debug` する。ラップトップの空きが実行ファイル 1 つ分を下回ったときも同じ。Bevy の `dynamic_linking` を使いたくなったら、`target/<profile>/deps/` の共有ライブラリも持ち帰って `LD_LIBRARY_PATH` に加える
- Ctrl-C の後にデスクトップで cargo が残り、次の実行がロック待ちになるのが目立ったら、rc を別のファイルで送り、ssh の標準入力が閉じたらデスクトップ側で cargo を止める
- devShell の評価が毎回遅いと感じたら、nix-direnv が `.direnv/` に残す profile を使う。nix-direnv の内部のファイル名に依存するので、最初は採らなかった
