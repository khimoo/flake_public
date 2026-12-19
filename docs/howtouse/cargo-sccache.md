# cargo の依存クレートを再利用する

利用目的 `programming` では、sccache が Rust の依存クレートのコンパイル結果を保存する。同じ依存クレートをビルドするときは、git worktree や `target/` が別でも結果を再利用できる。

対象は、レジストリや Git から取得し、`lib` または `rlib` として増分コンパイルなしでビルドするクレート。次の場合は worktree をまたいだ再利用の対象外になる。

- workspace 内のクレートとパス依存。release ビルドでも保存しない。
- proc-macro、build script、実行ファイル。
- `OUT_DIR` に Rust ソース以外のファイルを生成し、そのパスをコンパイル時に使うクレート。
- RustOwl や Clippy など、`rustc` 以外の実行ファイルをコンパイラとして呼ぶビルド。
- features、プロファイル、`RUSTFLAGS`、コンパイラ、環境変数 `CARGO_TARGET_DIR` の値が異なるビルド。
- 環境変数 `NIX_RUSTFLAGS` を設定したビルド。

## 再利用を確かめる

```sh
systemctl --user status sccache
sccache --show-stats
```

`sccache --zero-stats` で統計だけをリセットしてから、まだビルドしていない worktree で `cargo build` を実行する。再び `sccache --show-stats` を実行すると、再利用したコンパイルが `Cache hits (Rust)` に表示される。

## 一時的に無効にする

sccache だけを止めるには `systemctl --user stop sccache` を実行する。cargo は引き続き [build.slice](cargo-build-slice.md) で動く。再開するには `systemctl --user start sccache` を実行する。

1 回のビルドでラッパー全体を外すには `RUSTC_WRAPPER= cargo build` を使う。このビルドは build.slice への移動も経由しない。

## キャッシュを空にする

コンパイル結果は既定で `~/.cache/sccache` に最大 10 GiB 保存する。共有する生成ソースは `~/.cache/cargo-out-dir` に保存する。以下は保存先が既定の場合の手順。保存先を変えている場合は実際のパスを指定する。

```sh
systemctl --user stop sccache
rm -rf -- ~/.cache/sccache ~/.cache/cargo-out-dir
systemctl --user start sccache
```

`~/.cache/cargo-out-dir` を消すと、生成ソースを使うクレート（serde など）とその依存元は、既存の `target/` でも次のビルドで 1 回コンパイルし直される。

## 設計

ラッパーは cargo を build.slice に移してから、対象の呼び出しを sccache に渡す。sccache サーバーが自分で rustc を起動するため、サーバーも build.slice のユーザーサービスとして動かす。cargo の scope 内でサーバーを起動すると、cargo の終了後もサーバーが scope に残る。サービスは、rustc がメモリ不足で強制終了されても再利用できるよう、`OOMPolicy=continue` で動かす。

サーバーへの接続には、マウント名前空間ごとの Unix ソケットを使う。別のローカルユーザーからコンパイルを実行されないように、ソケットをユーザー専用のディレクトリに置く。名前空間を分けたビルドは、サーバーから同じファイルを参照できるとは限らないため、同じ名前空間のソケットがあるときだけ接続する。

`cargo build -j` は cargo が同時に要求するクレート数を制限する。sccache が起動する rustc のスレッド数には、サーバーから見える全 CPU を上限とする sccache 自身の jobserver が使われる。sccache を通らない rustc は cargo の jobserver を使う。 [sccache v0.15.0 の jobserver](https://github.com/mozilla/sccache/blob/v0.15.0/src/jobserver.rs)

`nix develop` や direnv で付く `-rpath $out/lib` は worktree ごとに異なる。これが proc-macro の共有ライブラリに入ると、その proc-macro を使うクレートのキャッシュも外れる。ラッパーは proc-macro をコンパイルするときだけ、この rpath を `NIX_LDFLAGS` から外す。

serde や thiserror が `include!` で読み込む生成ソースのパスには `OUT_DIR` が入る。ラッパーは Rust ソースだけを含む `OUT_DIR` を、ファイル名と内容が同じなら同じパスになるようにコピーする。sccache がコンパイル結果を間引くときに生成ソースを消さないよう、コピー先を別のディレクトリに置く。コピーの更新日時は固定する。新しい日時のままだと、cargo が変更とみなして次のビルドで再コンパイルするため。

workspace 内のクレートとパス依存を渡さないのは、proc-macro が直接読むファイル（GraphQL のスキーマなど）の変更が sccache の鍵に入らず、古い結果が使われるため。cargo がそれ以外のクレートにだけ付ける `--cap-lints` で見分ける。

ビルドを Ctrl-C で止めても、サーバーが起動した rustc は、コンパイル中のクレートが終わるまで動き続けることがある。

ラッパーは sccache に渡す環境変数から `CARGO_CACHE_RUSTC_INFO` も外し、端末と systemd から起動したエージェントで同じ結果を再利用できるようにする。

実装は [sccache.home.nix](../../props/development/sccache.home.nix) と [cargo-sccache.sh](../../props/development/cargo-sccache.sh) にある。
