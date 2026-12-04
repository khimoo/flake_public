# X のいいねとブックマークの保存の設計

使い方: [X のいいねとブックマークの保存と意味検索](../howtouse/xsaved.md)
実装: [xsaved_base.star](../../config/elements/xsaved_base.star)（共通の値）、[serve_xsaved.star](../../config/elements/serve_xsaved.star)（DB と検索）、[collect_xsaved.star](../../config/elements/collect_xsaved.star)（取得と計算、定期実行）、[xsaved_backup.star](../../config/elements/xsaved_backup.star)、[xsaved-env](../../packages/xsaved-env/default.nix)
ホストの分け方を決めた経緯: [xsaved-oci.md](./xsaved-oci.md)

ツール本体（取得、登録、OCR、埋め込み、検索）の設計は xsaved の `docs/design.md` にあり、この文書は、二つのホストに分けて動かすための環境、データベース、定期実行を扱う。

## 使いみち

xsaved は、gallery-dl で X のいいね欄とブックマーク欄、返信先と引用元を取得し、Postgres（pgvector と PGroonga）に登録し、ruri-v3-310m と Qwen3-VL-Embedding-2B の埋め込みと RapidOCR の文字で検索する。
埋め込みは RX 6600 の GPU で計算するので、[mimikopi-env](./mimikopi-env.md) と同じく、uv が取得する Python に ROCm 版の torch を入れて FHS 環境で動かす。
Postgres には拡張が二つ要る。いいね欄とブックマーク欄の取得と、OCR と埋め込みの計算は、定期的に実行する。

## 取得と計算をするホストと、DB と検索のサーバーに分ける

| 状態 | 書き込む側 | ほかのホストでの扱い |
|---|---|---|
| DB | `collect_xsaved` のホスト（nixos-desktop）の `xsaved`。ssh で転送した unix ソケット越しに書く | `serve_xsaved` のホスト（nixos-oci）の検索サーバーは読むだけ |
| `tweets/`、`huggingface/hub` | `collect_xsaved` のホスト | サーバーは rsync で受け取った写しを、検索の表示とバックアップに使う |
| `backup/` | サーバー | なし |
| DB のスキーマと xsaved のコミット | `collect_xsaved` のホストの `xsaved-update` | サーバーへ同じコミットを `git push` で送る |

X の Cookie と GPU は nixos-desktop にあり、使うときだけ起動する。検索とバックアップは常に動いていてほしいので、常時稼働のサーバーに置く。
状態ごとに書き込む側を一つに決めるので、ホストをまたぐ書き込みの競合は起きない。

`serve_xsaved` はサーバーの側の利用目的で、`expose_services` と一緒に選ぶ。`collect_xsaved` は取得と計算の側の利用目的で、接続先を `find_home_server` から求める。
DB の名前はサーバーのユーザーの表（`[users.xsaved]`）の `database` で決まり、`collect_xsaved` は全ホストの TOML（`machines`）からサーバーの表を読む。同じ名前を二つのホストに書かない。
データと本番用の checkout の場所、`xsaved-env` に渡す引数、Postgres のメジャー版は、どちらの側も [xsaved_base.star](../../config/elements/xsaved_base.star) から読む。
サーバーの `xsaved` は `status`、`search`、`similar`、`serve` だけを実行し、ほかのサブコマンドは `collect_xsaved` のホストで実行するよう案内して止まる。サーバーの `tweets/` は受け取った写しなので、サーバーで取得や登録をすると、写しと DB が送り手の知らない状態になる。

### DB には ssh で転送した unix ソケットで接続する

`collect_xsaved` のユーザーユニット `xsaved-db-tunnel` が、サーバーの `/run/postgresql/.s.PGSQL.5432` を `$XDG_RUNTIME_DIR/xsaved-db/` へ転送する。
PostgreSQL をネットワークに出さず、サーバーの peer 認証がそのまま使えるので、パスワードが要らない。
ssh は転送先の PostgreSQL が止まっていてもローカルのソケットを作るので、取得と計算のユニットは `ExecStartPre` で `pg_isready` の応答を最大 2 分待つ。
転送は `Wants=` で指定する。`Requires=` にすると、転送の再起動で計算中のユニットまで止まる。
サーバーの sshd は `ClientAliveInterval = 30`、`ClientAliveCountMax = 3` にする。取得の途中で nixos-desktop の電源が切れても、約 90 秒で接続を閉じ、DB のトランザクションと rsync のロックを解く。

`xsaved` は FHS 環境の中で動き、そこには `/etc/ssh` がないので、[connect_ssh.star](../../config/elements/connect_ssh.star) の Host ブロックが読まれない。
`collect_xsaved` は、`find_home_server` と `lan_ssh_key` の公開値から ssh の設定ファイルを作り、転送、写し、`xsaved-update` のどれにも `ssh -F` で渡す。

### DB に書く前にファイルをサーバーへ送る

約束は「DB の行が指すファイルと、取得済みの記録が指すメタデータは、行が確定する前からサーバーにある」ことである。サーバーのバックアップはダンプを先に取るので、ダンプにある行のファイルはすでに届いている。
xsaved は、gallery-dl が終わるたびと `ingest` の直前に `XSAVED_PUBLISH` の `xsaved-publish` を実行し、失敗したら DB に書かない。`delete` は、DB の行を消す前に `XSAVED_UNPUBLISH` の `xsaved-publish --remove` で写しのファイルを消す。

[publish.sh](../../modules/home-manager/xsaved/publish.sh) は、中断しても写しが壊れない順に送る。

- `media/` は `--ignore-existing` で送る。手元で壊れたファイル（電源断で長さ 0 になったものなど）が、正常な写しを上書きしない。
- 次に `meta/`、最後に gallery-dl の記録を送る。記録が先に届くと、その写しから復元したときに画像が取り直されない。記録は大きさと更新時刻が同じまま中身が変わりうるので `--checksum` を付ける。
- `--delete` は付けない。手元のデータが欠けたときに、写しまで消さない。消すのは `--remove` に渡された一覧のファイルだけで、写しにないファイルがあっても成功する。前回の `delete` が途中で止まっても、同じコマンドで完了させるため。
- 受け手は `--rsync-path` でサーバーのデータディレクトリの `write.lock` を取る。バックアップの途中でファイルが入れ替わらない。ロックはサーバーの中だけにあり、nixos-desktop が落ちてもロックは残らない。

nixos-desktop では、gallery-dl、`ingest`、`delete` を実行するサブコマンド（`fetch`、`ingest`、`retry`、`sync`、`delete`）が `$XDG_RUNTIME_DIR/xsaved-write.lock` を排他で取る。共有にすると、別の `xsaved` が取得したファイルを、送る前に `ingest` が DB に登録しうる。
`XSAVED_PUBLISH` は xsaved がこのロックを持ったまま子プロセスとして実行するので、`xsaved-publish` は手元のロックを取らない。取るとデッドロックする。
`sync` 1 回で `XSAVED_PUBLISH` は 3 回以上実行されるので、`xsaved-publish` は送るだけにする。
OCR、埋め込み、タグ付け、`migrate` はロックを取らない。DB だけに書き、`pg_dump` は一つの時点の状態を写すので、バックアップと同時に動いてもよい。

## FHS 環境を mimikopi-env と分ける

[packages/xsaved-env](../../packages/xsaved-env/default.nix) は mimikopi-env と同じ形の buildFHSEnv で、ROCm 版の torch が読むライブラリを持つ。
mimikopi-env を、名前とデータディレクトリを引数で受け取る汎用の環境に作り替えれば定義は一つで済むが、耳コピの環境にも手が入る。
用途が二つのうちは別の環境にし、三つ目が出てきたときにまとめるかを決める。

代わりに、同じ版の torch を二つの subvol に一つずつ持つ。
btrfs は subvol をまたぐハードリンクを作れないので、uv のキャッシュを共有しても環境へはコピーになる。
mimikopi-env で測ったときは、ROCm 版の torch の環境は展開後に約 15GB、`compress=zstd` でディスク上は約 5GB だった。

## データを SATA の専用 subvol に置く

nixos-desktop では、SATA SSD に `@xsaved` を作り、`~/.local/share/xsaved` にマウントする（[xsaved_data.star](../../config/elements/xsaved_data.star)。ユーザーの表（`[users.xsaved]`）の `data_subvolume` で subvol を指定し、`xsaved_data` を `purposes` に挙げる）。
取得したメディアと、uv の環境とモデルのチェックポイントはどれも大きく、読み書きはシーケンシャルが中心なので、[disk-tiering.md](./disk-tiering.md) の分け方ではコールド層に当たる。

取得したツイート（`tweets/`）と、取得し直せる環境（`venv/`、`uv-cache/`、`python/`、`huggingface/`）を一つの subvol に置く。
subvol を分ければスナップショットやバックアップの単位を分けられるが、手で作る subvol が増える。
サーバーへ送るのは `tweets/` と `huggingface/hub` だけである。

マウントの扱いは `@mimikopi` と同じで、作る前の switch や再起動で起動を止めないよう `nofail` を付け、`xsaved-env` が起動時に `mountpoint -q` で確かめて、マウントされていなければ止まる。
この確認は、`data_subvolume` を指定した構成では既定で有効になる（`check_mount` で明示もできる）。
確認の目的は、nofail のマウントに失敗したときにルート側を埋めないことで、`xsaved_data` を使わない単一ディスクのホスト（nixos-oci やテスト用の構成）には守るものがない。
`xsaved-publish` も送る前に同じ確認をする。マウントされていない空のディレクトリを送っても写しは消えないが、`--hub` の送信は `xsaved-env` の外で動くので、ここで止める。そうした構成では、データはホームの下にそのまま置かれる。
[tests/default.nix](../../tests/default.nix) は `nofail` が付いていることを確かめる。

## Postgres を OS のサービスで動かす

[serve_xsaved.star](../../config/elements/serve_xsaved.star) が、`serve_xsaved` が有効になったユーザーごとに、NixOS の `services.postgresql` でデータベースを作る。
データベース名はサーバーのユーザーの表（`[users.xsaved]`）の `database` で決まり、OS の作成処理、サーバーの接続先、`collect_xsaved` の接続先に同じ値が渡る。
名前は、NixOS 側が superuser として実行する SQL と、xsaved の接続文字列に埋め込むので、英小文字、数字、`_` だけの 63 バイトまでに限る（先頭は数字以外）。
[tests/default.nix](../../tests/default.nix) は、Home Manager 側の名前のデータベースを Postgres が作ることを確かめる。

データベースはそのユーザーが所有し、Unix socket の peer 認証で接続する。パスワードは使わない。
nixpkgs の `ensureDBOwnership` はユーザーと同じ名前のデータベースにしか使えないので、所有者は `postgresql-setup` の最後に `ALTER DATABASE` で付ける。
拡張は所有者には作れないので、同じ所で superuser として作る。pgvector と PGroonga の control ファイルには `trusted = true` がなく、superuser でないロールは `CREATE EXTENSION` を実行できない（Postgres 17.11、pgvector 0.8.2、PGroonga 4.0.5、nixpkgs 26.05 の 4feb8eb で確認）。superuser が拡張を作ったデータベースを一般ロールに所有させれば、そのロールで migrate、全文検索、距離計算が通る。xsaved の migrate の `CREATE EXTENSION IF NOT EXISTS` は、作成済みなら何もしない。

拡張を作るには superuser が要るので、Home Manager だけではデータベースを用意できない。
`serve_xsaved` は `needs` に `nixos_system` を挙げるので、NixOS の設定を作らないホスト（Home Manager を単独で使う構成）で選ぶと confgen が止まる。

Postgres のメジャー版は 17 に固定する（`xsaved_base` の公開値）。既定値は `system.stateVersion` で決まり、メジャー版が変わるとデータディレクトリの移行が要るからである。

データディレクトリは既定の `/var/lib/postgresql/17` のままにする。
データベースに入るのは本文、メタデータ、OCR の文字、ベクトル（ツイート 1 件あたり ruri が 3KB と Qwen が 8KB、画像 1 枚あたり 8KB）で、メディアは入らない。

## GPU を使う計算はロックで順番にする

二つの実行が同時に埋め込みのモデルを VRAM に載せると、どちらかが足りなくなる。
毎時の `xsaved-process` と手で始めた `xsaved embed` が重なったときや、同じホストのほかのユーザーが使ったときに起きる。
[collect_xsaved.star](../../config/elements/collect_xsaved.star) が、ロックファイル `/run/xsaved-gpu.lock` を tmpfiles で作り、`xsaved-env` が `XSAVED_GPU_LOCK` でその場所を渡す。
`xsaved embed` は、計算の前にこのファイルの排他ロックを取り、ほかの実行が終わるまで待つ。計算する対象がなければ、モデルを読み込まず、ロックも取らない。

ロックファイルは root が持つ 0644 のファイルにする。flock は読み取りで開いたファイルにも掛けられるので、どのユーザーも使え、消したり書き換えたりはできない。
検索サーバーはサーバーの CPU で検索語を埋め込むので、GPU のロックを使わない。サーバーの `xsaved-env` には `XSAVED_GPU_LOCK` を渡さない。
## アカウント名をリポジトリに書かない

いいね欄を取得する X のアカウント名は、データディレクトリの `x-user` から `xsaved-env` が読む。
このリポジトリは公開しているので、Nix の設定に書くと GitHub のアカウントと X のアカウントが結び付く。

## checkout をそのまま実行する

`xsaved` はユーザーの `~/.local/share/xsaved-app` の checkout を `uv run --project ... --frozen` で実行する。
ML の依存（ROCm 版の torch の wheel など）は xsaved の `uv.lock` で決まっていて、Nix のパッケージにすると uv の lock と二重に管理することになる。

`xsaved` は、埋め込みと OCR を使うサブコマンド（`ocr`、`embed`、`tag`、`frames`、`search`、`serve`）のときだけ `--extra ml` を付ける。
ほかのサブコマンドでは uv が ML の依存を取得も更新もしないので、ROCm 版の torch の取得や更新に失敗しても、ツイートの取得と登録は続く。
`uv run` は `--exact` を付けなければ、指定されていない extra のパッケージを venv から消さないので、venv は一つで足りる。

本番用の checkout は両方のホストの `~/.local/share/xsaved-app` にあり、開発用の checkout（nixos-desktop では `~/sagyo/xsaved`）とは分ける。
定期実行は起動時に `xsaved migrate` も実行するので、開発用の checkout を実行すると、未コミットの変更や作業中のブランチが保存済みのデータに作用する。
nixos-desktop では、本番用の checkout を `~/sagyo` の外の `~/.local/share/xsaved-app` に置き、開発のつもりで編集しにくくする。
サブボリュームの中に置かないのは、新しいマシンでサブボリュームのマウント前に clone すると、マウントがその checkout を隠すからである。
`pull-repos` の対象にも入れない。入れると、`pull-repos` がバックアップを取らずに本番用の checkout を更新する。
本番用の checkout は nixos-desktop の `xsaved-update` で更新する。新しいコミットは次の定期実行の起動時に `xsaved migrate` でスキーマを変えるので、`xsaved-update` は次の順に実行する。

1. 定期実行を止め、動いている `xsaved-sync` と `xsaved-process` の終わりを待ち、`xsaved-frames` を止める。手元の書き込みのロックも取り、手で動かしている取得の終わりを待つ。
2. サーバーで `xsaved-backup` を実行し、検索サーバーを止める。サーバーが `xsaved_backup` を選んでいなければ写さない。
3. nixos-desktop の checkout で `git pull --ff-only` を実行し、同じコミットをサーバーの checkout へ `git push` する。サーバーの checkout は `receive.denyCurrentBranch=updateInstead` にしてあり、push で作業ツリーも更新される。GitHub の鍵をサーバーに置かずに済む。
4. nixos-desktop で `xsaved migrate` を実行し、定期実行、`xsaved-frames`（動いていたときだけ）、サーバーの検索サーバーを起動し直す。途中で失敗しても起動し直す。

スキーマの変更を取り込み忘れないよう、取得と計算の三つのサービスはどれも始めに `xsaved migrate` を実行する。
二つが同時に始まっても同じ SQL を二度流さないよう、xsaved の migrate は Postgres の advisory lock を取る。

## 定期実行

[collect_xsaved.star](../../config/elements/collect_xsaved.star) が取得と計算、[xsaved_backup.star](../../config/elements/xsaved_backup.star) がバックアップの systemd user timer を定義する。

`xsaved-sync` は、nixos-desktop の起動の 5 分後に 1 回、その後は前回の起動から 1 時間ごとに、いいね欄とブックマーク欄と、返信先と引用元を取得して登録する。
gallery-dl は取得済みのツイートが 20 件続いたら止まるので、普段の実行は数秒から十数秒で終わる。
初回は取得済みのツイートがないので、それぞれの欄を最後まで辿る。前の実行が終わるまで、timer は次の実行を始めない。

`xsaved-process` は、起動の 15 分後に 1 回、その後は 1 時間ごとに、本文の埋め込み、OCR、画像の埋め込み、タグ付け（PixAI Tagger）、新しいタグの別名の取得（Danbooru）、本文の埋め込みの順で実行する。別名の取得はネットワークを使う。
nixos-desktop は使うときだけ起動するので、時刻を決めると、その時刻に起動していない日は計算されず、取得した分が翌日まで検索に出ない。
計算する対象がなければ、xsaved はモデルを読み込まないので、毎時でも空振りの実行は軽い。
本文の埋め込みは数分で終わるので先に済ませ、取り込んだ直後から意味検索できるようにする。
OCR の文字は ruri の入力に入るので、最後にもう一度本文を埋め込む。入力が変わったツイートだけが計算される。
OCR は CPU の全コアを使うので、`Nice=19` と `IOSchedulingClass=idle` で前面のアプリに譲る。
最後に、取得したモデル（`huggingface/hub`）をサーバーへ送り、サーバーの最後のバックアップの成功が 48 時間以内かを確かめる。サーバーには画面がなく、[failure_notify](../../config/elements/failure_notify.star) の通知が見えないので、古ければ `xsaved-process` を失敗にして nixos-desktop で通知する。
nixos-desktop では pomu を linger にしているので、ログインを待たずに OS の起動時に実行される（[tailscale.md](./tailscale.md#ログインしていなくてもユーザーの-timer-を動かす)）。

`xsaved-backup` はサーバーで毎日 6:00 に動く。`Persistent=true` なので、止まっていて逃した分は次に起動したときに実行される。
## 動画のフレームは別のユニットで計算する

`xsaved-frames` は、動画から取り出したフレームを、8 秒、4 秒、2 秒、1 秒ごとの順に埋め込み、タグを付ける（`xsaved frames`）。
2026-10-26 の全動画（3,165 本）を最後まで計算すると約 55 時間かかり、その間 GPU のロックを持つ。
`xsaved-process` に入れると、終わるまで次の計算が始まらず、新しいツイートが何日も検索に出ない。
そこで、別のユニットにし、`xsaved-process` が始めに止めて、終わったら起動し直す。
毎時の計算が先に GPU を使い、残りの時間でフレームを計算する、という順番がユニットの構成で決まる。
毎時の `xsaved-process` は、手で止めた `xsaved-frames` も起動し直す。GPU を空けたいときは、`xsaved-process.timer` と `xsaved-frames` の両方を止める。
フレームは 1 枚ずつ記録されるので、止めても次の起動は続きから始まる。GPU を使いたいユーザーも、止めてよい。
止めたときは成功として終わるので、失敗の通知は出ない。

`xsaved-update` は `xsaved-frames` も止め、動いていたときだけ、取り込んだコードで起動し直す。

`xsaved-sync`、`xsaved-process`、`xsaved-frames`、`xsaved-backup` には `X-SwitchMethod = "keep-old"` を付け、switch のときに動いていれば入れ替えない。新しい定義は次の実行から使われる。
Home Manager の sd-switch は、定義が変わって動いているユニットを止めて起動し直し、oneshot の起動が終わるまで待つ。2026-10-23 に、取り込み直後の長い `xsaved-process` の途中で switch したところ、処理を最初からやり直し、`home-manager-pomu.service` が 5 分で時間切れになった。

## 退けた案

- mimikopi-env を汎用化して両方から使う。上の「FHS 環境を mimikopi-env と分ける」に書いた理由で、今は退けた。
- xsaved を Nix のパッケージや flake input にする。上の「checkout をそのまま実行する」に書いた理由で退けた。
- 取得と登録用の venv と ML 用の venv を分ける。ML のサブコマンドが uv の同期に失敗して venv を中途半端に書き換えても、取得と登録を巻き込まずに済むが、venv の場所と uv の設定が二組になるので退けた。
- Postgres をユーザーの systemd サービスで動かす。データディレクトリをユーザーが持てるが、起動、拡張の読み込み、更新を自分で書くことになる。NixOS のモジュールで足りるので退けた。

## 代償

`xsaved` と、xsaved の環境の Python を使うものは、`xsaved-env` の中で実行する必要がある。
`@xsaved` がマウントされていない間は、`xsaved-env` は何も実行せずに止まり、定期実行は失敗として記録される。
nixos-desktop を起動していない間は、新しいいいねは取得されない。止まっていた期間のいいねは、X の一覧に残っている分だけが次の起動で取得される。
ROCm 版の torch を、耳コピの環境と別に持つ。

## Web UI はサーバーで常駐させる

検索語をベクトルにするには、ruri と Qwen3-VL-Embedding を読み込む必要があり、CPU で約 4.8 GB のメモリを使い、読み込みに時間がかかる。
[xsaved_web_resident.star](../../config/elements/xsaved_web_resident.star) は `xsaved-web-server.service` を `default.target` で常駐させ、`--preload` で起動時にモデルを読み込む。初回の検索で読み込みを待たずに済み、常駐するメモリは Oracle Cloud の回収の判定（メモリの使用率）にも出る（[xsaved-oci.md](./xsaved-oci.md)）。
検索語の埋め込みはサーバーの CPU（aarch64 の `ml-cpu`）で計算し、保存済みのベクトルは nixos-desktop の GPU で計算したものを比べる。
ユーザーのセッションが OS の PostgreSQL より先に立ち上がっても失敗しないよう、起動前に PostgreSQL のソケットを最大 60 秒待つ。

結果は検索方法ごとの列に並べ、RRF でまとめない。理由は xsaved の `docs/design.md` にある。

ブラウザからは、どの端末でも `http://xsaved.home.arpa/` で開く。手元の Caddy から xsaved を動かすホストの門番を通り、`use_xsaved` を選んだホストだけが届く（[tailnet-web.md](./tailnet-web.md)）。
門番は `serve_xsaved` の公開値の `web_port` へ渡す。
名前が tailnet に 1 つなので、1 台で `serve_xsaved` を選べるのは 1 人までにしている。
## バックアップを Google Drive に restic で写す

X で消えたツイートは取り直せない。like.js の取り込みでも、29,611 件のうち 2,698 件がすでに取得できなかった。
保存したデータが唯一の写しになるので、サーバーの `xsaved-backup` が毎日 6:00 に Google Drive へ写す。nixos-desktop の `@xsaved` とサーバーの写しに加えて、三つ目の場所になる。

写すのは、取得したツイート（`tweets/`、メタデータとメディア）、データベース全体のダンプ、埋め込みモデル（`huggingface/hub`）、写したときの flake_public と xsaved のコミットの記録（`backup/revisions`）である。
データベースのうち `tweets/` から作り直せないのは、最初に見つけた日時（`first_seen_at`）だけだが、OCR の文字と埋め込みのベクトルを作り直すには GPU で約 1 日かかる。
ダンプは約 1.2 GB で、全体を写しても Drive の空き（約 340 GiB）に対して小さいので、丸ごと写して復元を一度の読み込みで済ませる。
ダンプは圧縮しない形式にする。圧縮すると、一行増えただけでも後ろのバイト列がすべて変わり、restic が前の日の写しと重なる部分を再利用できなくなる。
uv の環境は uv.lock から作り直せるので写さない。
埋め込みモデルは、配布元が消すと同じモデルを取り直せず、保存済みのベクトルと比べる検索ができなくなるので写す。ruri と Qwen を合わせて約 5 GB で、Drive の空きに対して小さい。

`xsaved-backup` は、サーバーのデータディレクトリの `write.lock` を取ってから、`pg_dump`、`restic backup` の順に実行する。rsync の受け手も同じロックを取るので、写している間にファイルが入れ替わらない。ファイルは DB の行より先に届くので、ダンプにある行のファイルはすでにある。
計算は DB だけに書くので、何時間もの埋め込みの途中でもバックアップできる。
成功したら `backup/last-success` に時刻を書き、nixos-desktop の `xsaved-process` がその新しさを確かめる。

`xsaved-restore-check` は、最新のバックアップから復元できるかを、本番のデータとデータベースに触れずに確かめる。
ダンプを一時的な Postgres に読み込み、件数、全文検索の索引、ベクトルの比較を確かめる。
`tweets/` は約 29 GB あり、丸ごと戻すと時間とディスクを使うので、メディアは全ファイルがスナップショットにあることを一覧で確かめ、一部だけ戻して中身のハッシュをデータベースと照合する。

restic のリポジトリは Google Drive に直接置き、restic の rclone バックエンドで読み書きする。
rclone はサーバー専用の OAuth クライアント（scope `drive.file`）で認可した `gdrive-xsaved:` を使い、リポジトリは `gdrive-xsaved:xsaved-oci-backup` にする。nixos-desktop の `gdrive:` と同じクライアントを使うと、サーバーから Minecraft や papis のバックアップも消せる。`drive.file` では別のクライアントが作ったファイルが見えないので、nixos-desktop から写していた `gdrive:xsaved-backup` は世代を残したまま更新を止めた。

世代は GFS（日次 7、週次 4、月次 12）で残す。最新の状態だけを写すと、手元で消えたり壊れたりしたデータが次の写しにも反映される。データは追加がほとんどなので、世代を残しても増える容量は小さい。
写しは restic で暗号化する。X ではいいねは本人にしか見えないので、何にいいねしたかの一覧は非公開の情報で、ダンプには X のアカウント名も入る。
パスワードと rclone の設定は `secrets/xsaved-backup.yaml` に sops で暗号化して置き、Home Manager の secrets が switch のたびに `~/.config/xsaved/restic-password` と `~/.config/xsaved/rclone.conf` へ書き出す。
`secrets/secrets.yaml` と分けるのは、sops のファイルは受信者の一つを足すとファイル全体を復号できるからである。`secrets/secrets.yaml` には自宅のホストへログインする `lan_ssh_key` があるので、クラウドの VM の鍵を受信者にしない。`secrets/xsaved-backup.yaml` の受信者は、今の鍵とサーバー専用の age 鍵にする。今の鍵（Bitwarden にもある）があれば、ほかのホストからもパスワードを取り戻せる。
暗号文はリポジトリにないあいだ、`xsaved_backup` を選んだホストの評価が「`secrets/xsaved-backup.yaml` がリポジトリにない」で止まる（`repoPath` が、ないファイルを名前で示して止める）。

退けた案:

- `tweets/` を `rclone sync` でそのまま Drive に写す。世代が残らず、手元で消えたファイルは Drive からも消える。暗号化するには rclone の crypt を別に設定する必要がある。
- nixos-desktop から写す。サーバーに秘密を置かずに済むが、nixos-desktop を起動しない日はバックアップが止まる。

## 未確定

- いいねが増えたときのデータベースの大きさ。ベクトルの索引（HNSW）を作るかどうかと合わせて、実データで決める。
