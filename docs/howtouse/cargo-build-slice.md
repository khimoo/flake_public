# cargo のビルドの優先度

実装: [build_slice.home.nix](../../props/development/build_slice.home.nix) / [cargo-build-slice.sh](../../props/development/cargo-build-slice.sh)

利用目的 `programming` を選んだユーザーの cargo と、その子プロセスは、systemd のユーザー slice `build.slice` に入る。[sccache](cargo-sccache.md) が引き受けたコンパイルは、同じ slice の `sccache.service` で動く。
CPU やメモリが足りないときは、デスクトップのアプリを優先し、ビルドを遅らせる。ほかに負荷がなければ、ビルドは CPU を使い切れる。

cargo の使い方は変わらない。ターミナル、direnv、`nix develop`、Neovim（rust-analyzer、RustOwl）、AI エージェントのどこから起動しても入る。

## 確かめる

ビルド中に次を実行すると、`cargo-<番号>.scope` の下に cargo が表示される。rustc は cargo から直接起動された場合はこの scope に、sccache から起動された場合は `sccache.service` に表示される。

```sh
systemctl --user status build.slice
```

表示されないときは、次を順に調べる。

- `~/.cargo/config.toml` に `rustc-wrapper` があるか。
- 環境変数 `RUSTC_WRAPPER` か、プロジェクトの `.cargo/config.toml` の `rustc-wrapper`（sccache など）で上書きしていないか。上書きしたビルドは `build.slice` に入らない。
- コンパイルなしで終わる `cargo test` や `cargo run` だけが入らないなら、`CARGO_CACHE_RUSTC_INFO` が `0` か。この変数はログイン時に読み込むので、初めて適用したあとは一度ログアウトする。

## 入らないもの

- rust-analyzer と RustOwl のサーバー自体（それぞれが起動する cargo は入る）
- cargo を通さずに直接実行した rustc と、できた実行ファイルの直接の実行
- PID の名前空間を分けたサンドボックスの中の cargo と、ユーザーの systemd に接続できない環境の cargo。どちらも通常どおりビルドできる。

`cargo run` で起動したプログラムも `build.slice` に入る。ゲームの動作を見るときにほかのビルドと重なって遅ければ、`target/` の実行ファイルを直接起動する。

## 設計

cargo のラッパーを PATH に置かず、`~/.cargo/config.toml` の `rustc-wrapper` を使う。
devShell の cargo は PATH の先頭に来て、RustOwl は自分の sysroot の cargo を絶対パスで起動するので、PATH のラッパーでは両方とも対象にならない。`config.toml` は、どの cargo も読む。

ラッパーは自分と親の cargo を slice に移すようユーザーの systemd に頼み、移ったあとでコンパイルを実行する。cargo の標準入出力と終了コードはそのまま使える。

cargo は `rustc` の情報を `target/` に保存し、コンパイルするものがなければラッパーを一度も呼ばない。テストバイナリだけを実行する cargo も slice に入れるため、`CARGO_CACHE_RUSTC_INFO=0` で保存をやめる。代わりに cargo の起動ごとに rustc への問い合わせが増える（nixos-desktop で約 0.15 秒）。

`MemoryHigh` は割合で指定し、ホストごとの値を書かない。超えるとビルドのメモリが回収されて遅くなるが、強制終了はされない。
`IOWeight` は、NVMe のスケジューラが `none` だと順番に影響しないので設定しない（参考: [Cargo defaults ate 483 GB](https://mah3uz.com/blog/cargo-defaults-ate-483-gb) の 13 節）。
