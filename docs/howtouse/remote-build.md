# リモートビルド

ラップトップ（`nixos-spin713`）のビルドは、デスクトップ（`nixos-desktop`）で行われます。
`nix build`、`nix develop`、direnv、`nixos-rebuild` のいずれも、特別なオプションを追加せず通常通り実行できます。
ただし `cargo run` だけは対象外のため、代わりに `cargo remote-run` を使用します。

設計: [リモートビルドの設計](../architecture/remote-build.md)

## 普段使う

両ホストが tailnet に参加しており（[tailscale.md](./tailscale.md) 参照）、デスクトップが起動していれば利用できます。
ラップトップの `pomu` ユーザーには `~/.ssh/id_lan` が必要です（`remote_build` が `lan_ssh_key` を通して、switch 時に書き出します）。

```sh
nix develop
nixos-rebuild switch --flake .#nixos-spin713 --sudo
```

バイナリキャッシュにあるパスはラップトップが直接ダウンロードし、デスクトップでビルドされるのは実際にビルドが必要な derivation のみとなります。
どこでビルドされたかは `-v` オプションで確認できます。ログに `on 'ssh-ng://desktop-ts'` と出力されていれば、デスクトップでビルドされています。

```sh
nix build -v .#<出力> 2>&1 | grep '^building'
```

ビルドが不要な状態で通信経路だけをテストしたいときは、毎回名前が変わる derivation をビルドします。

```sh
nix build -v --no-link --impure --expr \
  "derivation { name = \"rb-test-$(date +%s)\"; system = \"x86_64-linux\"; builder = \"/bin/sh\"; args = [ \"-c\" \"echo ok > \$out\" ]; }" \
  2>&1 | grep -E '^building|cannot build'
```

## デスクトップに接続できないとき

ビルドが必要なコマンドを実行すると、最大 10 秒待機したあとに次のエラーで失敗します。
自動的にローカルビルドへフォールバックすることはありません（理由は[設計](../architecture/remote-build.md#spin713-では手元でビルドしないmax-jobs--0)を参照）。

```
cannot build on 'ssh-ng://desktop-ts': error: failed to start SSH connection to 'desktop-ts'
Failed to find a machine for remote build!
```

失敗した原因は nix-daemon のログから確認できます。

```sh
journalctl -u nix-daemon --since -10min | grep ssh
```

- `Could not resolve hostname nixos-desktop`: ラップトップが tailnet に接続されていません。`tailscale status` を確認してください。
- 接続がタイムアウトする: デスクトップの電源が切れているか、サスペンド状態になっています。
- `Permission denied (publickey)`: `/home/pomu/.ssh/id_lan` が存在しません。switch すると書き出されます。
- `Host key verification failed`: デスクトップのホスト鍵が変更されています。`sudo ssh-keygen -R nixos-desktop -f /root/.ssh/known_hosts` で古いエントリを削除すれば、次回接続時に新しい鍵が登録されます。

問題をすぐに解決できない場合は、そのコマンドにだけ手元のジョブ数を指定してローカルでビルドします。
リモートビルダーへの接続を試みずに即座に開始したい場合は、`--builders ''` も併せて指定します。

```sh
nix develop --max-jobs 4
```

## `cargo run` をデスクトップでビルドする（`cargo remote-run`）

cargo は nix-daemon を経由しないため、通常の `cargo run` では上述のリモートビルドが機能しません。
`cargo remote-run` は `cargo run` と同等の引数を受け取り、デスクトップ上でビルドを行った上で、生成された実行ファイルを手元で実行します。GUI アプリケーションの画面も手元に表示されます。
direnv で devShell に入ったプロジェクト内で利用します（spin713 の `pomu` は、[hosts/purposes.dsl](../../hosts/purposes.dsl) で利用目的 `program_on_home_server(nixos-spin713, pomu)` を選び、右辺から `cargo_remote_run` が入ります）。無効にするには `select` から外します。

```sh
cargo remote-run
cargo remote-run --release -- --foo bar  # -- の後ろは実行時の引数
cargo remote-run --bin dump_diagrams
```

実行ファイルはデバッグ情報を含んだ状態で手元に転送されます。
Bevy の debug ビルドは約 1 GB あるため、自宅 LAN 内でも転送に 20 秒ほどかかります。手元のストレージにもそれだけの空き容量が必要です。

ビルド中に Ctrl-C を押すと手元のプロセスは即座に停止しますが、デスクトップ側の cargo は実行中の rustc や build script が終了するまで稼働し続けます。
そのため、直後に再実行するとファイルロックの解放待ちが発生することがあります。

以下の環境・構成では利用できません。

- `.envrc` に `use flake` が記述されていない
- ワークスペース外へのパス依存（`path = "../other"`）がある（デスクトップには `target/`、`.git/`、`.direnv/`、および `.gitignore` の対象ファイルを除いたワークスペースのみが転送されます）
- 実行時に `target/` 内の共有ライブラリを参照する（Bevy の `dynamic_linking` feature など）
- プロジェクトの `.cargo/config.toml` で runner が設定されている
- デスクトップ側のログインシェルが bash ではない

デスクトップ側には、プロジェクトごとにソースコードのコピーと `target/` ディレクトリが残ります。
ディスク容量を空けたいときはプロジェクトのディレクトリごと削除してください。次回実行時は最初からのフルビルドになります。

```sh
ssh desktop-ts rm -rf .cache/cargo-remote-run/nixos-spin713/home/pomu/sagyo/aquaponics-sim
```

## `--build-host` でビルドする

`remote_build` を選んだユーザーのいないホストでは、`nixos-rebuild` に `--build-host` を指定してビルドします。
コマンド全体に `sudo` を付けるのではなく、オプションとして `--sudo` を渡してください。
全体を `sudo` で実行すると SSH 接続が root ユーザーとして試行され、`Permission denied (publickey)` で失敗します。

```sh
nixos-rebuild switch --flake .#<ホスト> --build-host pomu@nixos-desktop.local --sudo
```

アクティベートの直前に `sudo` のパスワードが求められます。

### LAN の外からビルドする

接続先に `desktop-ts` を指定し、`--use-substitutes` を付けます。
これにより、バイナリキャッシュにあるパスはデスクトップ経由で転送せず、手元で直接取得するようになります。

```sh
nixos-rebuild switch --flake .#<ホスト> --build-host desktop-ts --use-substitutes --sudo
```

### パスワードを聞かれずに切り替える

ビルドと切り替えの手順を分ければ、パスワードを入力せずに適用できます（`passwordless_rebuild` を選んだユーザーの `sudo nixos-rebuild` は NOPASSWD のため）。
ただし、flake の評価が計 2 回実行されます。

```sh
nixos-rebuild build --flake .#<ホスト> --build-host desktop-ts --use-substitutes \
  && sudo nixos-rebuild switch --flake .#<ホスト>
```

### 失敗するとき

- `Permission denied (publickey)`: コマンド先頭の `sudo` を外し、`--sudo` で実行してください。`sudo` なしでも失敗する場合は、手元に `~/.ssh/id_lan` が存在するかを確認します。
- `Host key verification failed`: デスクトップのホスト鍵が変わっているか、クライアントの `~/.ssh/known_hosts` に古いエントリが残っています。`ssh-keygen -R nixos-desktop.local` で古いエントリを削除すると、次に接続するとき新しい鍵が受け入れられます。
- `error: cannot add path '/nix/store/...' because it lacks a signature`: いずれかのホストで `pomu` ユーザーが trusted ユーザーになっていません。両ホストで `nix store info --store daemon` を実行し、`Trusted: 1` になるか確認してください（`pomu` が `wheel` グループに所属していれば `Trusted: 1` になります）。
- `ping: nixos-desktop.local: System error`: 初回は Avahi のキャッシュが空なだけの場合があるため、数秒待ってから再試行してください。
- `nixos-desktop.local` が `192.168.122.*` に解決される: デスクトップ側の libvirt 仮想ブリッジでもホスト名がアドバタイズされています。デスクトップ上で `getent hosts nixos-desktop.local` を実行し、LAN 側（`192.168.11.*`）以外が返される場合は、`props/network/ssh_server.nixos.nix` の `nixos` に `"services.avahi.denyInterfaces": ["virbr0", "vnet*"]` を追加してください。

## 別のマシンから switch する（`--target-host`）

デスクトップの flake_public のチェックアウトで次を実行すると、評価とビルドをデスクトップで行い、結果を spin713 にコピーして切り替えます。
適用されるのはデスクトップのチェックアウトの内容です。

```sh
nixos-rebuild switch --flake .#nixos-spin713 --target-host pomu@nixos-spin713.local \
  --sudo --ask-sudo-password
```

実行すると最初に spin713 の `pomu` の sudo パスワードを聞かれます。
spin713 で実行されるアクティベートのコマンドは、NOPASSWD の対象（`passwordless_rebuild` が許す `nixos-rebuild` だけ）に入らないためです。

`nixos-spin713.local` は Avahi（mDNS）で解決するので、両方のマシンが同じ LAN にいるときだけ使えます。

## ホストを追加する

デスクトップでビルドを行うホストを追加するときは、次の手順で進めます。

1. [machine-ssh.md](./machine-ssh.md) の「マシンの追加手順」に従い、age 鍵を配置して `hosts/<ホスト>/default.nix` を追加します。
2. [hosts/purposes.dsl](../../hosts/purposes.dsl) の `select` に `remote_build(<ホスト>, <ユーザー>)` を追加します。任せる先は、事実 `service_host(builds)` と `service_user(builds)` で決まります。接続できないときに手元でビルドさせない場合は、ホストの `default.nix` に `local_builds = false` も指定します。
3. switch してから、そのホストを tailnet に参加させます。`remote_build` は `ssh_route` と `tailscale` を依存として含めます。

`select` から `remote_build` を外すと、そのホストはデスクトップにビルドを任せなくなります。
`--build-host` で任せることもできなくなります。デスクトップから取り戻す成果物には署名がなく、取り込むユーザーを `trusted-users` に入れているのが `remote_build` だからです。

## ビルドを引き受ける側

ビルドを引き受けるホストとユーザーは、[hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `service_host(builds)` と `service_user(builds)` で指定します。クライアントが `remote_build` を選ぶと、引き受ける側へ自動的に `serve_builds` が導出され、そのユーザーを nix-daemon の `trusted-users` に入れます。

同時に実行するジョブの数は、引き受ける側の `nix.settings.max-jobs`（既定の `"auto"` は CPU のスレッド数）で決まります。任せる側の `maxJobs`（32）は割り振りの目安で、上限は引き受ける側がかけます。
ホストの利用目的 `low_priority_nix` が `nix.daemonCPUSchedPolicy = "idle"` を設定するので、引き受けたビルドは、作業中は CPU を作業に譲り、作業していないときだけ全スレッドを使います。

任せる側が送るビルドの種類（`supportedFeatures`）は、事実 `build_features(<ビルダーホスト>)` で指定します（例: `["benchmark", "big-parallel", "kvm", "nixos-test"]`）。KVM の有無は評価では確かめないので、`kvm` と `nixos-test` は `/dev/kvm` のあるホストにだけ書きます。
