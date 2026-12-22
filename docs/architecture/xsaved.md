# X のいいねとブックマークの保存の設計

使い方: [X のいいねとブックマークの保存と意味検索](../howtouse/xsaved.md)
実装: [xsaved_base.nix](../../props/xsaved/xsaved_base.nix)（共通の値）、[serve_xsaved.nix](../../props/xsaved/serve_xsaved.nix)（DB と検索）、[collect_xsaved.home.nix](../../props/xsaved/collect_xsaved.home.nix)（取得と計算、定期実行）、[xsaved_backup.home.nix](../../props/xsaved/xsaved_backup.home.nix)、[xsaved-env](../../props/xsaved/xsaved-env/default.nix)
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
| DB のスキーマと xsaved のソース | nixos-desktop で migrate | 両ホストが同じ `flake.lock` の xsaved を使用 |

X の Cookie と GPU は nixos-desktop にあり、使うときだけ起動する。検索とバックアップは常に動いていてほしいので、常時稼働のサーバーに置く。
状態ごとに書き込む側を一つに決めるので、ホストをまたぐ書き込みの競合は起きない。

`serve_xsaved(m, u)` はサーバー側の規則、`collect_xsaved(m, u)` は取得と計算側の規則で、[hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `service_host(xsaved)` と `service_user(xsaved)` から接続先を引き、`serve_xsaved` と `ssh_route` を右辺で要求する。
DB の名前は [hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `xsaved_database(<サーバーのホスト>, <サーバーのユーザー>)` で決まり、`collect_xsaved` と `serve_xsaved` の規則が DSL 引数で受け取ってモジュールに渡します。同じ事実を二か所に定義すると重複のエラーになります。
データとflake input のストアパス、`xsaved-env` に渡す引数、Postgres のメジャー版は、どちらの側も [xsaved_base.nix](../../props/xsaved/xsaved_base.nix) から読む。
サーバーの `xsaved` は `doctor`、`status`、`search`、`similar`、`serve` だけを実行し、ほかのサブコマンドは `collect_xsaved` のホストで実行するよう案内して止まる。サーバーの `tweets/` は受け取った写しなので、サーバーで取得や登録をすると、写しと DB が送り手の知らない状態になる。

### DB には ssh で転送した unix ソケットで接続する

`collect_xsaved` のユーザーユニット `xsaved-db-tunnel` が、サーバーの `/run/postgresql/.s.PGSQL.5432` を `$XDG_RUNTIME_DIR/xsaved-db/` へ転送する。
PostgreSQL をネットワークに出さず、サーバーの peer 認証がそのまま使えるので、パスワードが要らない。
ssh は転送先の PostgreSQL が止まっていてもローカルのソケットを作るので、取得と計算のユニットは `ExecStartPre` で `pg_isready` の応答を最大 2 分待つ。
転送は `Wants=` で指定する。`Requires=` にすると、転送の再起動で計算中のユニットまで止まる。
サーバーの sshd は `ClientAliveInterval = 30`、`ClientAliveCountMax = 3` にする。取得の途中で nixos-desktop の電源が切れても、約 90 秒で接続を閉じ、DB のトランザクションと rsync のロックを解く。

`xsaved` は FHS 環境の中で動き、そこには `/etc/ssh` がないので、[ssh_host.nixos.nix](../../props/network/ssh_host.nixos.nix) の Host ブロックが読まれない。
`collect_xsaved` は、`unsafe` 引数で受け取った `service_host(xsaved)`・`service_user(xsaved)` と [ssh.nix](../../props/network/ssh.nix) の鍵パスから ssh の設定ファイルを作り、転送と写しに `ssh -F` で渡す。

### DB に書く前にファイルをサーバーへ送る

約束は「DB の行が指すファイルと、取得済みの記録が指すメタデータは、行が確定する前からサーバーにある」ことである。サーバーのバックアップはダンプを先に取るので、ダンプにある行のファイルはすでに届いている。
xsaved は、gallery-dl が終わるたびと `ingest` の直前に `XSAVED_PUBLISH` の `xsaved-publish` を実行し、失敗したら DB に書かない。`delete` は、DB の行を消す前に `XSAVED_UNPUBLISH` の `xsaved-publish --remove` で写しのファイルを消す。

[publish.sh](../../props/xsaved/publish.sh) は、中断しても写しが壊れない順に送る。

- `media/` は `--ignore-existing` で送る。手元で壊れたファイル（電源断で長さ 0 になったものなど）が、正常な写しを上書きしない。
- 次に `meta/`、最後に gallery-dl の記録を送る。記録が先に届くと、その写しから復元したときに画像が取り直されない。記録は大きさと更新時刻が同じまま中身が変わりうるので `--checksum` を付ける。
- `--delete` は付けない。手元のデータが欠けたときに、写しまで消さない。消すのは `--remove` に渡された一覧のファイルだけで、写しにないファイルがあっても成功する。前回の `delete` が途中で止まっても、同じコマンドで完了させるため。
- 受け手は `--rsync-path` でサーバーのデータディレクトリの `write.lock` を取る。バックアップの途中でファイルが入れ替わらない。ロックはサーバーの中だけにあり、nixos-desktop が落ちてもロックは残らない。

nixos-desktop では、gallery-dl、`ingest`、`delete` を実行するサブコマンド（`fetch`、`ingest`、`retry`、`sync`、`delete`）が `$XDG_RUNTIME_DIR/xsaved-write.lock` を排他で取る。共有にすると、別の `xsaved` が取得したファイルを、送る前に `ingest` が DB に登録しうる。
`XSAVED_PUBLISH` は xsaved がこのロックを持ったまま子プロセスとして実行するので、`xsaved-publish` は手元のロックを取らない。取るとデッドロックする。
`sync` 1 回で `XSAVED_PUBLISH` は 3 回以上実行されるので、`xsaved-publish` は送るだけにする。
OCR、埋め込み、タグ付け、`migrate` はロックを取らない。DB だけに書き、`pg_dump` は一つの時点の状態を写すので、バックアップと同時に動いてもよい。

## FHS 環境を mimikopi-env と分ける

[props/xsaved/xsaved-env](../../props/xsaved/xsaved-env/default.nix) は mimikopi-env と同じ形の buildFHSEnv で、ROCm 版の torch が読むライブラリを持つ。
mimikopi-env を、名前とデータディレクトリを引数で受け取る汎用の環境に作り替えれば定義は一つで済むが、耳コピの環境にも手が入る。
用途が二つのうちは別の環境にし、三つ目が出てきたときにまとめるかを決める。

代わりに、同じ版の torch を二つの subvol に一つずつ持つ。
btrfs は subvol をまたぐハードリンクを作れないので、uv のキャッシュを共有しても環境へはコピーになる。
mimikopi-env で測ったときは、ROCm 版の torch の環境は展開後に約 15GB、`compress=zstd` でディスク上は約 5GB だった。

## データを SATA の専用 subvol に置く

nixos-desktop では、SATA SSD に `@xsaved` を作り、`~/.local/share/xsaved` にマウントする（[xsaved_data.user.nix](../../props/xsaved/xsaved_data.user.nix)。規則 `xsaved_data` は [hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `xsaved_data_subvolume(<ホスト>, <ユーザー>)` から subvol 名を受け取り、選択で `xsaved_data` を選ぶ）。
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

[serve_xsaved.nix](../../props/xsaved/serve_xsaved.nix) が、`serve_xsaved` が有効になったユーザーごとに、NixOS の `services.postgresql` でデータベースを作る。
データベース名はサーバーのユーザーの `xsaved` の `database` で決まり、OS の作成処理、サーバーの接続先、`collect_xsaved` の接続先に同じ値が渡る。
名前は、NixOS 側が superuser として実行する SQL と、xsaved の接続文字列に埋め込むので、英小文字、数字、`_` だけの 63 バイトまでに限る（先頭は数字以外）。
[tests/default.nix](../../tests/default.nix) は、Home Manager 側の名前のデータベースを Postgres が作ることを確かめる。

データベースはそのユーザーが所有し、Unix socket の peer 認証で接続する。パスワードは使わない。
nixpkgs の `ensureDBOwnership` はユーザーと同じ名前のデータベースにしか使えないので、所有者は `postgresql-setup` の最後に `ALTER DATABASE` で付ける。
拡張は所有者には作れないので、同じ所で superuser として作る。pgvector と PGroonga の control ファイルには `trusted = true` がなく、superuser でないロールは `CREATE EXTENSION` を実行できない（Postgres 17.11、pgvector 0.8.2、PGroonga 4.0.5、nixpkgs 26.05 の 4feb8eb で確認）。superuser が拡張を作ったデータベースを一般ロールに所有させれば、そのロールで migrate、全文検索、距離計算が通る。xsaved の migrate の `CREATE EXTENSION IF NOT EXISTS` は、作成済みなら何もしない。

拡張を作るには superuser が要るので、Home Manager だけではデータベースを用意できない。
`serve_xsaved` は NixOS の設定を出すので、Home Manager を単独で使うホストで選ぶと構成の評価が止まる。

Postgres のメジャー版は 17 に固定する（`xsaved_base.nix` の `postgresql`）。既定値は `system.stateVersion` で決まり、メジャー版が変わるとデータディレクトリの移行が要るからである。

データディレクトリは既定の `/var/lib/postgresql/17` のままにする。
データベースに入るのは本文、メタデータ、OCR の文字、ベクトル（ツイート 1 件あたり ruri が 3KB と Qwen が 8KB、画像 1 枚あたり 8KB）で、メディアは入らない。

## GPU の利用順とプロセスの寿命

[GPU キュー](../../props/system/gpu_queue.nix) はユーザーごとに一つ動く。収集用の xsaved、mimikopi-env、Hermes の翻訳が同じ Unix ソケットに接続する。順番は接続を受け付けた時点で決まる。別ユーザーや直接起動したプログラムは対象外。[PolyStrata](../howtouse/local-llm.md#gpu-の共用) は別のユーザーで常駐するので、キューは [GPU を空けるコマンド](../../props/agents/polystrata/release.nix)を呼んで交代する。

キューが GPU プロセスを起動する。接続が切れれば実行中の処理を止める。キュー自体の再起動時は systemd が同じサービスに残ったプロセスを終了する。前面の作業中は新しい処理を開始せず、実行中のバッチに SIGTERM を送る。自動実行の xsaved は前面作業が終わるまで待ち、DB に残る未処理分から再開する。

[翻訳の設定](../../props/agents/translate_hermes.home.nix) が Vulkan 版 llama-server をキューに渡す。翻訳の間だけ一つの Hermes 接続にサーバーを貸す。次の翻訳まで最大 45 秒保温し、バッチやゲームが来たら翻訳完了後に解放する。サーバーを借りられないときは、翻訳プラグインが CPU の小さいモデルに切り替える。モデルの選択は訳の質に関わるので、キューではなくプラグインが決める。Hermes のフック全体の時間制限を外すため、他のプラグインが応答しない場合も Hermes は待つ。翻訳の HTTP 通信には個別の制限がある。

検索は CPU で実行する。検索サーバーのモデルのアイドル解放は GPU キューから独立している。

## アカウント名をリポジトリに書かない

いいね欄を取得する X のアカウント名は、データディレクトリの `x-user` から `xsaved-env` が読む。
このリポジトリは公開しているので、Nix の設定に書くと GitHub のアカウントと X のアカウントが結び付く。

## checkout をそのまま実行する

両ホストの `XSAVED_PROJECT_DIR` は `inputs.xsaved.outPath` を指す。
`uv sync --frozen --inexact --no-install-project` で依存を同期し、`python -m xsaved` でストアの `src` を実行する。setuptools は wheel のビルドでもソースディレクトリに書き込むため、本体のインストールは省く。
ML の依存（ROCm 版の torch の wheel など）は xsaved の `uv.lock` で決まっていて、Nix のパッケージにすると uv の lock と二重に管理することになる。

`xsaved` は、埋め込みと OCR を使うサブコマンド（`ocr`、`embed`、`tag`、`frames`、`search`、`serve`）のときだけ `--extra ml` を付ける。
ほかのサブコマンドでは uv が ML の依存を取得も更新もしないので、ROCm 版の torch の取得や更新に失敗しても、ツイートの取得と登録は続く。
`uv sync --inexact` は指定されていない extra のパッケージを venv から消さないので、venv は一つで足りる。

バックアップには `inputs.xsaved.rev` を記録する。更新時の停止、バックアップ、適用と再開の順序は[更新手順](../howtouse/xsaved.md#xsaved-を更新する)を参照。

スキーマの変更を取り込み忘れないよう、取得と計算の三つのサービスはどれも始めに `xsaved migrate` を実行する。
二つが同時に始まっても同じ SQL を二度流さないよう、xsaved の migrate は Postgres の advisory lock を取る。

## 定期実行

[collect_xsaved.home.nix](../../props/xsaved/collect_xsaved.home.nix) が取得と計算、[xsaved_backup.home.nix](../../props/xsaved/xsaved_backup.home.nix) がバックアップの systemd user timer を定義する。

`xsaved-sync` は、nixos-desktop の起動の 5 分後に 1 回、その後は前回の起動から 1 時間ごとに、いいね欄とブックマーク欄と、返信先と引用元を取得して登録する。
gallery-dl は取得済みのツイートが 20 件続いたら止まるので、普段の実行は数秒から十数秒で終わる。
初回は取得済みのツイートがないので、それぞれの欄を最後まで辿る。前の実行が終わるまで、timer は次の実行を始めない。

`xsaved-process` は、起動の 15 分後に 1 回、その後は 1 時間ごとに、本文の埋め込み、OCR、画像の埋め込み、タグ付け（PixAI Tagger）、新しいタグの別名の取得（Danbooru）、本文の埋め込みの順で実行する。別名の取得はネットワークを使う。
nixos-desktop は使うときだけ起動するので、時刻を決めると、その時刻に起動していない日は計算されず、取得した分が翌日まで検索に出ない。
計算する対象がなければ、xsaved はモデルを読み込まないので、毎時でも空振りの実行は軽い。
本文の埋め込みは数分で終わるので先に済ませ、取り込んだ直後から意味検索できるようにする。
OCR の文字は ruri の入力に入るので、最後にもう一度本文を埋め込む。入力が変わったツイートだけが計算される。
OCR は CPU の全コアを使うので、`Nice=19` と `IOSchedulingClass=idle` で前面のアプリに譲る。
最後に、取得したモデル（`huggingface/hub`）をサーバーへ送り、サーバーの最後のバックアップの成功が 48 時間以内かを確かめる。サーバーには画面がなく、[failure_notify](../../props/system/failure_notify.nix) の通知が見えないので、古ければ `xsaved-process` を失敗にして nixos-desktop で通知する。
nixos-desktop では pomu を linger にしているので、ログインを待たずに OS の起動時に実行される（[tailscale.md](./tailscale.md#ログインしていなくてもユーザーの-timer-を動かす)）。

`xsaved-backup` はサーバーで毎日 6:00 に動く。`Persistent=true` なので、止まっていて逃した分は次に起動したときに実行される。
## 動画のフレームは別のユニットで計算する

`xsaved-frames` は、動画から取り出したフレームを、8 秒、4 秒、2 秒、1 秒ごとの順に埋め込み、タグを付ける（`xsaved frames`）。
フレームは 24 枚、埋め込みは 32 件、タグは 64 枚を一区切りにする。PyTorch のキャッシュを VRAM から解放するため、区切りごとにプロセスを終了する。終了コード 75 を受け取ったラッパーは次の処理を列の末尾に入れる。タイマーを分けることで、動画が残っていても毎時の処理を開始できる。

更新時は `xsaved-frames` も止め、動いていたときだけ新しい世代で起動し直す。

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
[xsaved_web_resident.home.nix](../../props/xsaved/xsaved_web_resident.home.nix) は `xsaved-web-server.service` を `default.target` で常駐させ、`--preload` で起動時にモデルを読み込む。初回の検索で読み込みを待たずに済み、常駐するメモリは Oracle Cloud の回収の判定（メモリの使用率）にも出る（[xsaved-oci.md](./xsaved-oci.md)）。
検索語の埋め込みはサーバーの CPU（aarch64 の `ml-cpu`）で計算し、保存済みのベクトルは nixos-desktop の GPU で計算したものを比べる。
ユーザーのセッションが OS の PostgreSQL より先に立ち上がっても失敗しないよう、起動前に PostgreSQL のソケットを最大 60 秒待つ。

結果は検索方法ごとの列に並べ、RRF でまとめない。理由は xsaved の `docs/design.md` にある。

ブラウザからは、どの端末でも `http://xsaved.home.arpa/` で開く。手元の Caddy から xsaved を動かすホストの門番を通り、`use_xsaved` を選んだホストだけが届く（[tailnet-web.md](./tailnet-web.md)）。
門番は [serve_xsaved.nix](../../props/xsaved/serve_xsaved.nix) の `web_port` へ渡す。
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
