# xsaved を Oracle Cloud と desktop に分ける設計（flake_public の構成は実装済み、切り替えは未実施）

現在の設計: [xsaved.md](./xsaved.md)、[gce-offload.md](./gce-offload.md)
使い方と人が行う準備（秘密、OAuth、checkout）: [xsaved.md](../howtouse/xsaved.md)

GCE の利用をやめ、xsaved の今の使い方を無料の範囲で続けるための設計案である。
実装する人は、この文書から構成、変更する場所、切り替えの順番を決められる。

「実測」は 2026-12-03 に `nixos-desktop` の一時ディレクトリで動かした結果、「文書」は公式文書かソースで確かめたこと、「未確認」は実機で確かめていないことを指す。

## 構成

```text
nixos-desktop（使うときだけ起動）               nixos-oci（Oracle A1、aarch64、常時稼働）
  Firefox の Cookie                                PostgreSQL 17（xsaved の唯一の DB）
  xsaved-sync / process / frames                   xsaved-web-server（検索、CPU で検索語を埋め込む）
  ~/.local/share/xsaved（@xsaved）                  ~/.local/share/xsaved（メディアの写し）
      │  rsync（tailnet の ssh）  ────────────▶      │
      │  DB の unix ソケット（ssh 転送）──────▶       └─ xsaved-backup ─▶ Google Drive（restic）
nixos-desktop / nixos-spin713 のブラウザ ─▶ 手元の Caddy ─▶ nixos-oci の門番 ─▶ Web UI
```

状態ごとに、書き込む側を一つに決める。

| 状態 | 書き込む側 | ほかのホストでの扱い |
|---|---|---|
| DB | desktop の `xsaved`（ssh 転送越し） | nixos-oci の検索サーバーは読むだけ |
| `tweets/`（メタデータ、メディア、gallery-dl の記録） | desktop | nixos-oci は rsync で受け取った写し |
| `huggingface/hub` | desktop | 同上。検索とバックアップに使う |
| `backup/`（ダンプと記録） | nixos-oci | なし |
| DB のスキーマとアプリのコミット | desktop の `xsaved-update` | nixos-oci へ同じコミットを送る |

この分担なら、ホストをまたぐ書き込みの競合は起きない。
両方のホストで xsaved を動かして DB を同期する形は、競合の解決を自分で書くことになるので採らない。

## 先に分かった制約

- **今の取り込み処理は、遠くの DB に書くと遅すぎる。** `ingest` は、変わっていないツイートも 1 件ずつ upsert する。desktop から大阪リージョンの公開エンドポイントまでの TCP 接続は約 55 ms だった（実測、4 回とも 54〜57 ms）。55 ms の遅延を足した中継を通して実際の `ingest` を動かすと、500 件で 30 秒、1,000 件で 58 秒かかった。2 回目も同じだった（実測）。時間は件数に比例するので、約 3 万件なら 1 回の `ingest` に約 29 分かかる（推定）。`sync` は `ingest` を 2 回以上呼ぶので、毎時の実行が終わらない。xsaved 本体の変更が前提になる（[xsaved 本体の変更](#xsaved-本体の変更)）。
- **aarch64 のホストは、今の desktop では評価できない。** confgen は評価中に、対象ホストの system で build して実行する。試しに aarch64 のホストを足すと、confgen の build で評価が止まった（実測）。confgen だけを x86_64 で動かすと、`serve_xsaved` と `xsaved_web_resident` を含む構成の toplevel まで評価できた。`nix build --dry-run` では、ダウンロードは 403 MiB で、ビルドするのは設定ファイルやラッパーなどの小さな derivation だった（実測）。
- **Oracle に独自のイメージは使えない。** Always Free のテナンシーでは、対象外のイメージからインスタンスを作れない（[文書](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)）。NixOS は Ubuntu から入れ替える。
- **desktop のディスクに余裕がない。** 空きは NVMe が 29 GB、SATA が 19 GB で、`@xsaved` は今マウントされていない（実測）。`@xsaved` の中身が残っているかは未確認である。

## 決定: PostgreSQL への接続は ssh の unix ソケット転送

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. ssh の unix ソケット転送（推奨）** | PostgreSQL をネットワークに出さない。パスワードが要らない。xsaved の接続文字列はソケットのディレクトリだけを変えればよい | desktop に転送用の常駐ユニットが要る |
| B. tailnet で待ち受け、パスワード認証（scram） | 常駐ユニットが要らない | パスワードを両ホストの秘密に置く。tailscale0 のアドレスが付くまで PostgreSQL が待ち受けられない。tailnet の全端末に 5432 が見える |
| C. desktop に DB を置き、ダンプを nixos-oci へ送って読み込む | 遅延の影響がなく、`ingest` の変更が要らない | DB が二つになり、desktop が消えると最新分を失う。約 2.1 GB の読み込みを更新のたびに実行する。サーバーを DB の置き場にするという決定に反する |

A は、ssh の転送越しでもサーバー側の peer 認証がそのまま使える。自分の権限で動かした sshd と PostgreSQL 17 で、`local all all peer` だけのデータベースに転送越しで接続できた（実測）。接続元は、サーバーでログインしたユーザーの sshd になる。

desktop のユーザーユニット `xsaved-db-tunnel.service` は次の形にする。

```ini
[Service]
RuntimeDirectory=xsaved-db
ExecStart=ssh -N -o BatchMode=yes -o ExitOnForwardFailure=yes -o StreamLocalBindUnlink=yes -o ServerAliveInterval=15 -L %t/xsaved-db/.s.PGSQL.5432:/run/postgresql/.s.PGSQL.5432 oci-ts
Restart=always
RestartSec=15

[Install]
WantedBy=default.target
```

ssh は、転送先の PostgreSQL が止まっていてもローカルのソケットを作り、`ExitOnForwardFailure=yes` でも終了しない（レビューで実測）。ユニットの起動直後にはソケットがまだなく、`After=` だけでは最初の実行が失敗する（レビューの VM テストで実測）。取得と計算のユニットは、`ExecStartPre` で `pg_isready` が成功するまで最大 2 分待ち、成功しなければ失敗する。
取得と計算のユニットは `Wants=` と `After=` で転送を指定する。`Requires=` は、転送の再起動で計算中のユニットまで止めうるので使わない。
nixos-oci の sshd には `ClientAliveInterval = 30` と `ClientAliveCountMax = 3` を設定する。desktop の電源が急に切れても約 90 秒で接続が閉じ、DB のトランザクションと rsync のロックが解放される。

## 決定: 検索語の埋め込みは nixos-oci の CPU で計算する

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. `ml-cpu` を aarch64 に対応させ、ruri と Qwen の両方を常駐させる（推奨）** | Web UI の 5 列がすべて残る | 速度が未確認。メモリを約 4.8 GB 使う |
| B. ruri だけを常駐させる | メモリが小さい。本文の意味検索は残る | 画像と動画を文章で探せない。モデルを選ぶ設定が xsaved に要る |
| C. 全文検索、PixAI タグ、似たツイートだけにする | ML の環境が要らない | 意味検索がなくなる |
| D. 検索語の埋め込みだけ desktop に頼む | 速い | desktop が止まっていると使えない。HTTP の API を新しく作る |

A を採る。「今のワークフローを大体再現する」には画像の意味検索が要り、依存の解決は確かめられた。

- torch 2.9.1 の `+cpu` の aarch64 wheel は download.pytorch.org にある。torchvision 0.24.1 の aarch64 wheel には `+cpu` が付かない（実測）。
- `environments` に aarch64 を足し、`ml` extra の全項目に `platform_machine == 'x86_64'` を付け、`ml-cpu` の torchvision を機種別に分けると、`uv lock` が通った。lock の差は torchvision 0.24.1 の追加だけで、aarch64 向けの wheel だけで 58 パッケージの導入計画を作れた（実測、インストールと実行は未確認）。
- `ml` のうち torch だけに x86_64 の条件を付けると、aarch64 の解決に PyPI の torch 2.15.0 と CUDA のパッケージが入る（実測）。`ml` の全項目に条件を付けるのはこのためである。

速度はリハーサルで測る。A1 の CPU（Neoverse N1）には bf16 の命令がないので、`torch.bfloat16` の Qwen が遅い可能性がある。fp32 にすると重みだけで約 8.5 GB になり、12 GB に収めにくい。
常駐後の検索が p95 で 60 秒以下、`MemoryPeak` が 8 GB 以下なら A で確定する（利用者の決定。個人用なので 30 秒から 1 分かかってもよい）。超えたら B、ruri だけでも超えたら C にする。
B のためのモデルを選ぶ設定は、A が不合格になってから作る。

検索語のベクトルは CPU、保存済みのベクトルは GPU で計算することになる。この組み合わせは GCE の CPU で今も使っている。

## 決定: NixOS は nixos-anywhere で入れ、更新は自動更新にする

入れ方:

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. Ubuntu の A1 に nixos-anywhere（推奨）** | nixos-gce と同じ手順。公式の kexec イメージの URL は aarch64 にも対応している（[ソース](https://raw.githubusercontent.com/nix-community/nixos-anywhere/main/src/nixos-anywhere.sh)） | desktop で aarch64 の評価が要る |
| B. nixos-infect | desktop で評価しなくてよい | 既存のパーティションを引き継ぐので `/boot` が小さい。宣言と実機のディスクがずれる |
| C. NixOS のイメージを取り込む | 起動した時点で NixOS になる | Always Free では使えない。`oci os` も動かない |

aarch64 の評価とビルド:

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. desktop で binfmt エミュレーションを有効にする（推奨）** | 1 行で、評価、`check.sh`、初回のビルドができる | confgen（Go）を QEMU の中でビルドするので遅い。Go が QEMU で落ちることがある（未確認） |
| B. confgen を常に x86_64 で動かす | エミュレーションが要らない | nixos-oci が自分を評価できず、自動更新ができない。`--build-host` も必須になる |
| C. nixos-oci を aarch64 のリモートビルダーにする | 速い | 最初の 1 台を作る時点では存在しない。止まると評価もできない |

更新は、nixos-gce と同じ `auto_upgrade` で、nixos-oci が毎日 03:00 に `main` を自分でビルドする。aarch64 ネイティブでビルドでき、`main` に入れる前に desktop の評価で確かめられる。
desktop から `--target-host oci-ts` で送る方法は、初回と急ぐときに使う。送るだけの運用は、desktop を起動しない間は更新が止まるので採らない。
再起動は自動にしない。カーネルの更新後は、月に 1 回を目安に手で再起動する。

`hosts/nixos-oci/hardware.nix` は nixpkgs の `virtualisation/oci-common.nix` と `oci-options.nix` を読み込み、`oci.efi = true` にする。nixos-gce と同じく `security.sudo.wheelNeedsPassword = false` と `nix.settings.trusted-users = ["@wheel"]` も書く。nixpkgs のモジュールだけでは sudo がパスワードを求め、信頼されるのは root だけなので（レビューで実測）、`sudo tailscale up` と `--target-host` が通らない。ディスクの初期化スクリプトは nixos-gce の `diskoScript` を共通のファイルに切り出し、候補のデバイスだけをホストごとに渡す。

ブートボリュームは 200 GB を 1 本にする。データ用を分けると、インスタンスを作り直すときに付け替えられるが、`tweets/` は desktop に、DB は Drive にもあるので、ボリュームを 2 本管理する手間に見合わない。

## 決定: 書き込む順番で整合を保ち、ホストをまたぐロックを使わない

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. ファイルを先に送ってから DB に登録し、バックアップはダンプを先に取る（推奨）** | 長い埋め込みの間もバックアップできる。desktop が落ちてもロックが残らない | xsaved に、登録の前にファイルを送る処理が要る |
| B. PostgreSQL の advisory lock を両ホストで使う | 今の `flock` と同じ考え方 | 何時間もの計算中はバックアップが始まらない。接続が切れるとロックだけが外れ、書き込みは続きうる |
| C. バックアップのときに desktop へ ssh して今の `flock` を取る | 変更が小さい | desktop が止まっているとバックアップできない |

A の約束は「DB の行が指すファイルと、取得済みの記録が指すメタデータは、行が確定する前から nixos-oci にある」ことである。

1. desktop の `xsaved` は、gallery-dl が終わるたびと `ingest` の直前に、`XSAVED_PUBLISH` のコマンドで `tweets/` を nixos-oci へ rsync する。失敗したら DB に何も書かない。取得したファイルは desktop に残るので、次の `sync` が登録する。gallery-dl の直後にも送るのは、`fetch_replies` と `fetch_quotes` が `ingest` より前に取得済みの行を確定するためである。送る前に確定すると、復元したときに JSON がないのに取り直されない。
2. nixos-oci の `xsaved-backup` は、ロックを取り、`pg_dump`、`restic backup` の順に実行する。ダンプにある行のファイルは、ダンプより前に届いている。
3. rsync の受け側は同じロックを取る（`--rsync-path='flock <lock> rsync'`）。バックアップの途中でファイルが入れ替わらない。ロックは nixos-oci の中だけにある。

OCR、埋め込み、タグ付けは DB だけに書く。`pg_dump` は一つの時点の状態を写すので、バックアップと同時に動いてもよい。

rsync に `--delete` は付けない。desktop のデータが欠けたときに、nixos-oci の写しまで消さないためである。`--max-delete` は上限まで消してから失敗するので、歯止めにならない。
`xsaved delete` は、消すファイルの一覧を `XSAVED_UNPUBLISH` に渡し、nixos-oci のそのファイルだけをロックの中で消す。順番は nixos-oci、desktop、DB とする。DB の行を最後に消すので、途中で止まっても同じコマンドで完了し、DB から消えたツイートの JSON が写しに残らない。

送り方は、中断しても写しが壊れない順にする。

- `media/` は `--ignore-existing` で送る。登録済みのメディアは変わらないものとして扱い、desktop で壊れたファイル（電源断で長さ 0 になったものなど）が正常な写しを上書きしないようにする。試すと、長さ 0 にしたファイルは写しに反映されず、新しいファイルだけが増えた（実測）。
- 次に `meta/` を送り、最後に gallery-dl の記録（sqlite3）を送る。一度に送ると、中断したときに記録だけが先に届き、その写しから復元しても画像が取り直されない（実測）。記録はサイズと更新時刻が同じまま中身が変わりうるので、`--checksum` を付ける。
- desktop では、gallery-dl、`ingest`、`delete` を実行するサブコマンドが排他ロックを取る。今の共有ロックでは、`fetch likejs` が書いたファイルを、送る前に `sync` の `ingest` が登録しうる。OCR、埋め込み、タグ付けはロックを取らない。バックアップが別のホストに移るので、長く持っても困らない。

`XSAVED_PUBLISH` は `xsaved-env`（FHS 環境）の中で動く。この環境には `/etc/ssh` がなく、`connect_ssh` の設定が読まれない（実測）。`xsaved-publish` には、`find_home_server` と `lan_ssh_key` の公開値から作った設定ファイルを `ssh -F` で渡す。中で `ssh -F` の設定が反映され、nixos-gce の名前を引けることを確かめた（実測、接続はしていない）。

同じ名前のメディアを本当に差し替えるときは、写しのファイルを `--remove` で消してから送り直す。この間にバックアップが取られると、そのファイルだけ DB のハッシュと合わない。手で行う操作に限られ、次のバックアップで揃うので許容する。

## 決定: ssh は OCI のセキュリティリストで閉じ、tailnet だけで使う

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. 導入時だけ 22 番を自宅の IP に開け、普段は OCI 側で閉じる。NixOS 側は開けたまま（推奨）** | 普段は公開 IP から届かない。tailscaled が壊れたら OCI 側を一時的に開けて入れる | 開閉が手作業で、リポジトリに残らない |
| B. 公開 IP で常に開ける（鍵認証だけ） | tailnet の障害に影響されない | sshd が常に攻撃を受ける |
| C. NixOS 側も tailscale0 だけに絞る | 二重に閉じる | tailscaled が壊れると、シリアルコンソールしか残らない |

使う要素は nixos-gce と同じ `expose_services`（`ssh_server`、`authorize_lan_key`、`tailscale`）、`tailnet_gate` にする。`find_home_server` はクライアント側だけで、nixos-oci には入れない。自宅へ入れる `lan_ssh_key` を nixos-oci に置かないためである。
UDP 41641 はセキュリティリストで開ける。tailnet の直接接続になりやすい。
Tailscale の管理画面で、nixos-oci の鍵の期限切れを無効にする。既定の期限で切れると、tailnet だけの構成では入れなくなる。

## 決定: 秘密は nixos-oci 専用の age 鍵と別ファイルに分ける

sops のファイルは、受信者の一つを足すとファイル全体を復号できる。`secrets/secrets.yaml` の受信者に nixos-oci の鍵を足すと、[gce-offload.md](./gce-offload.md) が避けた「クラウドの VM から `lan_ssh_key` を読める」状態になる。

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. `secrets/xsaved-backup.yaml` を作り、受信者を今の鍵と nixos-oci の鍵にする（推奨）** | nixos-oci が読めるのはバックアップの秘密だけ | `secrets` 要素がファイルを選べるようにする |
| B. `secrets/secrets.yaml` を nixos-oci でも復号する | 変更がない | 自宅へのログイン鍵を含む全秘密がクラウドに出る |
| C. バックアップを desktop から実行する | 秘密を置かなくてよい | サーバーがバックアップするという決定に反する |

ファイルには restic のパスワードと rclone の設定を入れる。
rclone は今の `gdrive:` と別の OAuth クライアントにし、scope は `drive.file` にする。今のクライアントを共有すると、nixos-oci から Minecraft や papis のバックアップも消せる。`drive.file` では別のクライアントが作ったファイルが見えないので、restic のリポジトリは新しく作る（`gdrive-xsaved:xsaved-oci-backup`）。古いリポジトリは世代を残したまま更新を止める。
OAuth の同意画面は「本番」にする。「テスト」のままだと、リフレッシュトークンが 7 日で切れる。

## 決定: desktop のデータは `@xsaved` を使い続ける

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. `@xsaved` に置き、`xsaved_data` と `check_mount` を使う（推奨）** | 今の構成のまま。マウントに失敗したら書き込みの前に止まる | SATA の空きが少ない |
| B. NVMe のホームに置く | マウントが要らない | 空きが 29 GB しかなく、`tweets/` と ROCm の環境が入らない |
| C. 処理が終わったメディアを desktop から消す | 容量が小さい | 両方に置くという決定に反する。`ingest` はファイルのない行を消すので、そのままでは壊れる |

desktop の PostgreSQL は使わない。`/var/lib/postgresql/17` に残るデータは、切り替えから 1 か月たってから消す。

## 決定: 回収に備えて Oracle Cloud Agent を動かす

回収の判定のうちメモリの指標は、Oracle Cloud Agent の Compute Instance Monitoring プラグインが送る（[文書](https://docs.oracle.com/en-us/iaas/Content/Compute/Tasks/manage-plugins.htm)）。エージェントのないイメージでは、コンソールの指標がすべて「No data」になる（[Reddit の報告](https://www.reddit.com/r/oraclecloud/comments/1foqs2t/)）。指標がないときに Oracle がどう判定するかは、公開された情報がない。

| 案 | 利点 | 欠点 |
|---|---|---|
| **A. NUR の `oracle-cloud-agent` を NixOS で常駐させる（採用）** | 検索サーバーの常駐（約 4.8 GB、40%）がメモリの指標に出て、回収の条件から外れる | NixOS のモジュールの前例がない。snap から取り出したバイナリなので、動くかは試すまで分からない |
| B. 復元の手順だけを用意する | 作業がない | 指標がないと、CPU とネットワークだけで判定されるおそれがある |
| C. わざと負荷をかける | 確実に条件から外れる | 計算の無駄。規約の意図に反するおそれがある |

A を採る。パッケージは [nur-combined の itscrystalline/oracle-cloud-agent](https://github.com/nix-community/nur-combined/blob/main/repos/itscrystalline/pkgs/oracle-cloud-agent/default.nix)（1.56.0-7、aarch64 対応、Ubuntu の snap から取り出したもの）を、flake_public に版を固定して取り込む。systemd のユニットは自分で書き、有効にするプラグインは Compute Instance Monitoring だけにする。
確かめるため、`oci-agent` のポリシーに `read metrics in tenancy` を足す。導入の翌日に `MemoryUtilization` が読めなければ、エージェントを外して B に戻る。どちらの場合も、復元の手順（インスタンスの作り直し、Drive の DB と desktop の `tweets/` からの復元）は書く。

## 定期実行

| ユニット | ホスト | 起動 |
|---|---|---|
| `xsaved-sync` | desktop | `OnBootSec=5min`、`OnUnitActiveSec=1h` |
| `xsaved-process` | desktop | `OnBootSec=15min`、`OnUnitActiveSec=1h` |
| `xsaved-frames` | desktop | `xsaved-process` が終わるたびに起動 |
| `xsaved-backup` | nixos-oci | 毎日 06:00、`Persistent=true` |
| `nixos-upgrade` | nixos-oci | 毎日 03:00 |

`xsaved-process` を 4:00 のままにすると、夜に起動していない desktop では起動直後に 1 回動くだけになり、その日に取得した分が翌日まで検索に出ない。
毎時にすると、計算するものがなくてもモデルを読み込むので、xsaved 本体で、対象がなければ読み込まないようにする。
毎時の `xsaved-process` は、手で止めた `xsaved-frames` も起動し直す。ゲームなどで GPU を空けるときは、`xsaved-process.timer` と `xsaved-frames` の両方を止める。使い方の文書の手順をこれに変える。

nixos-oci は画面がないので `failure_notify` の通知が見えない。`xsaved-process` の最後に、nixos-oci の最新のバックアップが 48 時間以内かを ssh で確かめ、古ければ失敗にする。desktop で通知が出る。

## flake_public の変更

要素:

| ファイル | 変更 |
|---|---|
| `config/elements/xsaved_base.star` | 新規。`[users.xsaved]` の検証、データと checkout の場所、`xsaved-env` の引数を公開値にする。設定は出さない |
| `config/elements/serve_xsaved.star` | PostgreSQL、門番、読むだけの `xsaved` に絞る。定期実行と GPU のロックを外す。sshd の `ClientAlive*` と、`git push` を受けるための git（`environment.systemPackages`）を足す |
| `config/elements/collect_xsaved.star` | 新規。`needs = ["nixos_system", "rocm_compute"]`、`requires = ["find_home_server"]`。DB の転送、`sync` / `process` / `frames`、GPU のロック、`xsaved-publish`、`xsaved-update` を持つ。接続先は `find_home_server` の `serve_xsaved`、データベース名は `machines` のサーバー側の表から読む |
| `config/elements/xsaved_data.star` | `serve_xsaved` の代わりに `xsaved_base` を読む |
| `config/elements/xsaved_backup.star` | 秘密を `secrets/xsaved-backup.yaml` から読み、rclone の設定も置く |
| `config/elements/xsaved_web_resident.star` | `xsaved-update` を外す |
| `config/elements/xsaved_web_socket.star` | 使うホストがなくなるので消す |
| `config/elements/secrets.star` | 寄与値に `file`（既定は `secrets/secrets.yaml`）を足す |
| `config/elements/oracle_cloud_agent.star` | 新規。nixos-oci だけで選ぶ。NUR のパッケージと systemd のユニット、Compute Instance Monitoring の有効化 |
| `config/elements/oci_agent.star` | 変えない。OCI のポリシー（リポジトリの外）に `read metrics in tenancy` を足す |
| `config/elements/emulate_aarch64.star` | 新規。`boot.binfmt.emulatedSystems = ["aarch64-linux"]` |
| `config/elements/machine_nixos_oci.star` | 新規。`machine_nixos_gce` から `x86_64_linux` を除いた形。事実は `linux` と `nixos_system` |

ホスト:

| ファイル | 変更 |
|---|---|
| `config/hosts/nixos-oci.toml` | 新規。`system = "aarch64-linux"`、`purposes = ["expose_services", "serve_xsaved", "xsaved_web_resident", "xsaved_backup", "auto_upgrade", "oracle_cloud_agent"]`、`[users.xsaved]` に `database`、`web_port`、`ml_extra = "ml-cpu"`、`backup_repository` |
| `config/hosts/nixos-desktop.toml` | 足す: `collect_xsaved`、`xsaved_data`、`emulate_aarch64`、`serve_builds`、`serve_kvm_builds`、`serve_workspace`。外す: `remote_build`、`cargo_remote_run`、`deploy_from_cache`。`[users.xsaved]` は `data_subvolume`、`hsa_override`、`check_mount` だけにする |
| `config/hosts/nixos-spin713.toml` | 外す: `deploy_from_cache`。`use_xsaved` と `remote_build` の接続先は自動で変わる |
| `config/hosts/nixos-gce.toml` | `serve_*` と `xsaved_web_resident` を外し、最後にファイルを消す |

モジュール、スクリプト、ほか:

| ファイル | 変更 |
|---|---|
| `packages/xsaved-env/default.nix` | DB のソケットのディレクトリと、`XSAVED_PUBLISH`、`XSAVED_UNPUBLISH` を引数で受け取る |
| `modules/home-manager/xsaved/publish.sh` | 新規。マウントを確かめ、`media/`、`meta/`、gallery-dl の記録の順に rsync する。`--remove` のときは、標準入力のパスだけを nixos-oci から消す |
| `modules/home-manager/xsaved/process.sh` | 最後に `huggingface/hub` を送り、バックアップの新しさを確かめる |
| `modules/home-manager/xsaved/backup.sh` | ロックをデータディレクトリのファイルに変え、成功した時刻を記録する |
| `modules/home-manager/xsaved/update.sh` | desktop 用にする（下の「更新」） |
| `modules/home-manager/xsaved/xsaved.sh` | サーバーでは `serve`、`search`、`similar`、`status` だけを許す。desktop ではファイルを書くサブコマンドを排他ロックにする |
| `hosts/nixos-oci/hardware.nix`、`hosts/cloud-disk.nix` | 新規。後者は nixos-gce と共有する |
| `.sops.yaml`、`secrets/xsaved-backup.yaml` | 受信者とファイルを足す |
| `.github/workflows/publish-nixos-cache.yml` | 変えない。リポジトリの変数 `FLAKE_CACHE_PUBLISH_ENABLED` を `false` にして止める |
| `tests/hosts.nix`、`tests/elements/xsaved.nix`、`tests/hosts/test-xsaved*.toml` | サーバーと収集の契約に分け、nixos-oci の契約を足す |
| `docs/` | [xsaved.md](./xsaved.md)、[使い方](../howtouse/xsaved.md)、[tailnet-web.md](./tailnet-web.md)、[remote-build.md](./remote-build.md) を新しい構成に合わせ、nixos-oci の手順を書く |

更新（desktop の `xsaved-update`）は、タイマーを止め、動いている処理の終わりを待ち、nixos-oci でバックアップし、検索サーバーを止め、両方の checkout を同じコミットにし、desktop から `xsaved migrate` を実行して、両方を再開する。nixos-oci の checkout へは、desktop から `git push`（`receive.denyCurrentBranch=updateInstead`）で送る。GitHub の鍵を nixos-oci に置かずに済む。

## xsaved 本体の変更

`~/sagyo/xsaved` の 810b885 を読んだ結果による。

1. **変わったツイートだけを書く（必須）。** `tweets` にメタデータの sha256 の列を足し、`register_tweets` は、sha256 と `liked`、`bookmarked` がすべて変わらない行を飛ばす。sha256 だけで決めると、いいね済みのツイートをブックマークしても `bookmarked` が付かない（レビューで実測）。書く行は psycopg の pipeline でまとめて送る。pipeline だけでも、1,000 件が 58 秒から 4.7 秒になった（実測）。sha256 の比較も入れるのは、毎時、全件の JSON を送り直さないためである。レビューの試作では、保存 3 万件と返信先 9 千件、遅延 55 ms で、変更のない `ingest` が 6.6 秒だった。`test_005_preserves_legacy_data_and_vectors` は、`tweets` に増える列を 1 つと仮定しているので直す。
2. **登録済みのメディアが欠けるか変わったら止める（必須）。** `sync_media` は、手元にないファイルの行を消し、大きさの変わったファイルの行を更新する。DB とファイルが別のホストにあると、desktop のデータが壊れただけで DB も壊れる。1 件でもあれば、何も書かずに失敗する。件数の上限だけでは、長さ 0 になったファイルの更新を止められない（レビューで実測）。`retry` も最初の `ingest` で止まるので、エラーに nixos-oci の写しから `rsync` で戻すコマンドを出す。X から消えたメディアは取り直せず、写しから戻すほうが確実である。欠けたままでよいときのために `ingest --accept-changed` を足す。
3. **DB に書く前にファイルを送る（必須）。** `run_gallery_dl` の終わりと `run_ingest` の先頭で、`XSAVED_PUBLISH` があれば実行し、失敗したら DB に書かない。`delete` は `XSAVED_UNPUBLISH` があれば、DB の行を消す前に実行する。
4. **計算する対象がなければモデルを読み込まない。** `embed`、`tag` に入れる。
5. **aarch64 の `ml-cpu`。** `pyproject.toml` と `uv.lock` を上の節のとおり変える。

## 移行手順

### 1. 準備

1. 済み（2026-12-03）。nixos-gce の DB のダンプ（`~/xsaved-rescue/xsaved-gce-20261203.dump`、951 MB）を desktop に取り、`tweets/` は desktop の `@xsaved` と差分 0 件だった。両方を restic のスナップショット `d916f135`（タグ `gce-rescue-20261203`、`rclone:gdrive:xsaved-backup`）に入れ、`check --read-data-subset=2%` が通った。
2. 一部済み。`@xsaved` は SATA の `data` に残っていて、中身は `tweets/` 29 GB、`venv` 16 GB、`uv-cache` 22 GB、`huggingface` 7 GB、`backup` 5.2 GB。switch の前に、ROCm の環境に要る空きを確かめる（SATA の空き 約 24 GB）。
3. xsaved 本体の変更を実装し、テストを通す。
4. Oracle のテナンシーに、ほかのインスタンスとボリュームがないことを `oci-agent` で確かめる。

### 2. ビルドを desktop に戻す

1. 一つの変更で、nixos-gce から `serve_builds`、`serve_workspace` を外し、desktop に `serve_builds`、`serve_kvm_builds`、`serve_workspace` を足して `remote_build`、`cargo_remote_run` を外す。`remote_build` を残すと、自分を任せる先に選んだとして confgen が止まる。desktop と spin713 の `deploy_from_cache` も外す。
2. GitHub の変数 `FLAKE_CACHE_PUBLISH_ENABLED` を `false` にする。
3. desktop、spin713 の順に switch し、spin713 から `nix build` と `cargo remote-run` を確かめる。

### 3. nixos-oci を作る

1. 済み。nixos-oci は NixOS 26.11 で動いていて、tailnet で `ssh oci-ts` できる。
2. [使い方の「バックアップの秘密」](../howtouse/xsaved.md#バックアップの秘密人が行う) で、nixos-oci の age 鍵、`.sops.yaml` の規則、OAuth クライアント、`secrets/xsaved-backup.yaml` を作る。暗号文と `.sops.yaml` は、どのホストの構成も変えないので、先に `main` へ入れてよい。
3. [使い方の「nixos-oci の checkout」](../howtouse/xsaved.md#nixos-oci-の-checkout) で、nixos-oci に xsaved の checkout を作る。

### 4. リハーサル

`main` に入れる時点が切り替えの時点になる。xsaved の構成を変えるコミットは、nixos-gce から `serve_xsaved` を外し、nixos-oci に足す。`main` に入れると、nixos-gce と nixos-oci がそれぞれの自動更新で入れ替わる。同じ `serve_xsaved` を 2 台が持つ状態は、どのコミットにもない（`find_home_server` が止める）。
`secrets` の変更（暗号文のファイルを選べるようにするコミット）だけは、ホストの構成を変えないので、先に `main` へ入れてよい。

1. 作業ブランチの nixos-oci の `purposes` に `xsaved_backup` を足したコミット（手順 3.2 の暗号文と同じコミット）を作る。
2. リハーサルの間だけ、手元の作業ツリーで nixos-oci の `purposes` から `auto_upgrade` を外し（コミットしない）、nixos-oci にだけ適用する。`auto_upgrade` を残すと、03:00 に `main` の構成に戻る。

   ```sh
   nixos-rebuild switch --flake .#nixos-oci --target-host oci-ts --sudo
   ```

3. nixos-gce の最新のダンプと `tweets/`、`huggingface/hub` を nixos-oci に入れる（下の切り替えの手順 2 と同じコマンド）。nixos-gce は動かしたままにする。
4. 検索の速度とメモリ（20 個の検索語で p95 60 秒以下、`MemoryPeak` 8 GB 以下）、`xsaved-backup`、`xsaved-restore-check` を確かめる。

nixos-desktop はリハーサルで switch しない。switch すると nixos-desktop の取得が nixos-oci の DB に書き、nixos-gce の取得と別の DB に分かれる。

### 5. 切り替え

1. nixos-gce で `nixos-upgrade.timer`、`nixos-upgrade.service`、xsaved のタイマーとサービスを止める。すべて `inactive` になってから次へ進む。タイマーだけを止めても、実行中の更新は止まらない。この後は nixos-gce で switch も再起動もしない。どちらもタイマーを再び動かす。

   ```sh
   ssh gce-ts 'sudo systemctl stop nixos-upgrade.timer nixos-upgrade.service; systemctl --user stop xsaved-sync.timer xsaved-process.timer xsaved-sync xsaved-process xsaved-frames xsaved-web-server'
   ssh gce-ts 'systemctl is-active nixos-upgrade.service; systemctl --user is-active xsaved-sync xsaved-process xsaved-frames xsaved-web-server'
   ```

2. nixos-gce から最後のダンプを取り、nixos-oci に読み込む。`tweets/` と `huggingface/hub` を nixos-desktop と nixos-oci に、`x-user` を nixos-desktop に rsync し、`--delete --checksum --dry-run` の差分が空であることを確かめる。

   ```sh
   ssh oci-ts 'systemctl --user stop xsaved-web-server xsaved-backup.timer'
   ssh gce-ts 'pg_dump -h /run/postgresql xsaved' | ssh oci-ts 'psql -h /run/postgresql -d xsaved -c "DROP OWNED BY CURRENT_USER" && psql -h /run/postgresql -d xsaved -q'
   # main の nixos-desktop は @xsaved をマウントしないので、切り替えの switch の前は手でマウントする。
   sudo mount -o subvol=@xsaved,noatime,compress=zstd /dev/disk/by-uuid/57ba3e14-4099-4708-a643-edfc45d3eb18 ~/.local/share/xsaved
   # 切り替えの時点の原本は nixos-gce なので、ここだけ --delete で揃える。付けないと、nixos-gce で消したツイートの
   # JSON が nixos-desktop に残り、次の ingest で DB に戻る。
   rsync -a --delete gce-ts:.local/share/xsaved/tweets/ ~/.local/share/xsaved/tweets/
   rsync -a gce-ts:.local/share/xsaved/x-user ~/.local/share/xsaved/x-user
   rsync -a gce-ts:.local/share/xsaved/huggingface/hub/ ~/.local/share/xsaved/huggingface/hub/
   rsync -a --delete ~/.local/share/xsaved/tweets/ oci-ts:.local/share/xsaved/tweets/
   rsync -a ~/.local/share/xsaved/huggingface/hub/ oci-ts:.local/share/xsaved/huggingface/hub/
   rsync -an --delete --checksum --itemize-changes gce-ts:.local/share/xsaved/tweets/ ~/.local/share/xsaved/tweets/
   rsync -an --delete --checksum --itemize-changes ~/.local/share/xsaved/tweets/ oci-ts:.local/share/xsaved/tweets/
   ```

3. 件数（`tweets`、`media`、`tweet_ruri`、`tweet_qwen`、`image_qwen`、`frame_qwen`）を nixos-gce と nixos-oci で比べる。
4. 作業ブランチを `main` に入れ（リハーサルで外した `auto_upgrade` は戻す）、nixos-oci、nixos-desktop、nixos-spin713 の順に switch する。nixos-spin713 は `use_xsaved` の接続先が nixos-oci に変わる。
5. nixos-desktop で `xsaved migrate`、`xsaved-sync`、`xsaved-process` を 1 回ずつ手で実行する。
6. nixos-oci で `xsaved-backup` と `xsaved-restore-check` を実行する。

戻すときは、`main` の変更を revert し、nixos-oci のダンプと nixos-desktop の `tweets/` を nixos-gce に書き戻してから、nixos-gce のタイマーを起動する。

### 6. GCE の撤去

1. 切り替えの翌日に、新しいいいねが検索に出てバックアップが成功していれば、nixos-gce と flake-cache-worker を停止する。課金の大半は VM の稼働時間である。
2. 14 日間問題がなければ、VM、ディスク、スナップショット、キャッシュと署名用のバケット、専用のサービスアカウント、WIF、GitHub の変数を消す。
3. tailnet から nixos-gce を消し、`config/hosts/nixos-gce.toml` を消す。`machine_nixos_gce` と `deploy_from_cache` は資産として残す。

Google Cloud のプロジェクトは消さない。Vertex AI を同じプロジェクトで使う。

## 検証

| 確かめること | 方法 | 合格 |
|---|---|---|
| aarch64 の評価 | desktop で nixos-oci の toplevel を評価、ビルド | 成功する |
| 構成の契約 | `bash scripts/check.sh` | 成功する |
| 毎時の取得の時間 | 新規 0 件で `xsaved-sync` を実行 | 5 分以内 |
| 新しいいいねの反映 | いいねを 1 件付け、`sync` と `process` を実行 | Web UI の 5 列のうち該当する列に出て、画像も表示される |
| 送信の中断 | 送っている途中で rsync を止め、写しで `ingest` と取得を実行 | 欠けたメディアが取り直される |
| 壊れたファイル | desktop の登録済みの 1 件を長さ 0 にして `sync`（テスト用の DB） | 失敗の通知が出て、写しと DB が変わらない |
| 接続の切断 | `sync` の途中で転送を止める | 失敗の通知が出て、次の実行で登録される |
| 検索の速度とメモリ | 20 個の検索語、`systemctl --user show -p MemoryPeak` | p95 で 60 秒以下、8 GB 以下 |
| バックアップ | 計算の途中で `xsaved-backup`、続けて `xsaved-restore-check` | 欠けたメディア 0 件、不一致 0 件 |
| 公開 IP | tailnet の外から 22、80、8780、5432 に接続 | すべて届かない |
| 門番 | `use_xsaved` のない端末から開く | 403 |
| 回収の判定に使われる指標 | 導入から 1 日後に、`oci-agent monitoring metric-data summarize-metrics-data --namespace oci_computeagent` で nixos-oci の `MemoryUtilization` を読む | 値が返り、20% を超えている |

## 残るリスク

- **インスタンスの回収。** 7 日間の CPU の 95 パーセンタイル、ネットワーク、メモリがすべて 20% 未満だと回収の対象になる（文書）。CPU とネットワークは満たす見込みで、メモリは検索サーバーの常駐で 20% を超える見込みである。ただし、メモリの指標は Oracle Cloud Agent が送るもので、NixOS では動いていない（文書）。Oracle Cloud Agent を動かして指標を送る（上の決定）が、NixOS で動くかは未確認である。回収で停止するのか削除するのかも未確認である。回収されても、`tweets/` は desktop、DB は最大 1 日前のものが Drive にある。
- **Always Free の縮小。** A1 の枠は 2026 年に 4 OCPU / 24 GB から減った。さらに減ると、意味検索を B か C に落とす必要がある。
- **A1 の空き不足。** 大阪で作れない期間が続くと、移行が始められない。
- **Drive の枠。** 今の 400 GiB は 2027-09 頃に失効する見込みである。
- **検索の速度。** A1 での Qwen の速度は未確認である。
- **X 側の変化。** 止まっていた期間のいいねは、X の一覧に残っている分しか戻らない。

## 利用者の決定（2026-12-04）

1. nixos-oci 用の秘密は `secrets/secrets.yaml` と別のファイルにする。今の `secrets/secrets.yaml` は整理しない（10 個の秘密はすべて使われていて、復号できるのは desktop と spin713 だけなので）。
2. Google Drive の OAuth クライアント（`drive.file`）と restic のリポジトリは新しく作る。
3. 回収に備えて Oracle Cloud Agent を動かし、指標が出るか確かめる。出なければ復元の手順だけにする。
4. `xsaved-process` は毎時にする。重すぎたら後で変える。
5. 検索の合格基準は p95 で 60 秒以下、`MemoryPeak` 8 GB 以下。

## レビューの指摘と扱い

別モデルの 2 つのエージェント（Codex の gpt-6.2-sol、Claude Opus 5.5）が、初稿（d0454ad）を試作で壊そうとした。
再現コマンドは作者が実行し直し、どの指摘も同じ結果になることを確かめた。VM テストの 2 件（番号 8 と 12）は、残っていた実行ログで確かめた。番号 13 は、中断した rsync で記録だけが先に届くところまでを再実行し、gallery-dl が取り直さないことはレビューの出力による。

| # | 指摘 | 見つけた側 | 扱い |
|---|---|---|---|
| 1 | `xsaved-env` の中では ssh の設定が読まれず、送信が失敗する | Claude | 反映。`ssh -F` で設定を渡す |
| 2 | `--max-delete=200` は 200 件消してから失敗する | 両方 | 反映。`--delete` をやめ、一覧のファイルだけを消す |
| 3 | 取得済みの記録がファイルより先に確定し、復元後に取り直されない | 両方 | 反映。gallery-dl の直後に送る |
| 4 | 同時に動く別の `xsaved` のファイルが、送る前に登録される | Claude | 反映。desktop で排他ロックにする |
| 5 | desktop で壊れたファイルが、写しと DB を上書きする | Claude | 反映。`--ignore-existing` と、変化を見つけたら止まる検査 |
| 6 | 同名のメディアの更新中に取ったバックアップで、ハッシュが合わない | Codex | 一部反映。通常の処理では起きない。手で差し替えるときだけ残り、次のバックアップで揃うので許容 |
| 7 | 削除の途中で止まると、復元後に削除したポストが戻る | Codex | 反映。nixos-oci、desktop、DB の順に消す |
| 8 | 止めた `nixos-upgrade.timer` が次の switch で動く | Claude | 反映。リハーサルの構成から `auto_upgrade` を外す |
| 9 | nixos-gce のタイマーだけ止めても、実行中の更新は止まらない | Codex | 反映。サービスも止めて確かめる |
| 10 | 欠けたメディアが 21 件あると `retry` が修復まで進まない | Codex | 一部反映。`retry` は止まるままにし、写しから戻す。X から消えたものは取り直せないため |
| 11 | sha256 だけで飛ばすと、ブックマークの印が付かない | 両方 | 反映。`liked` と `bookmarked` も比べる |
| 12 | 転送の準備を待たず、起動後の最初の実行が失敗する | 両方 | 反映。`pg_isready` を待つ |
| 13 | 中断した rsync が、gallery-dl の記録を先に送る | Claude | 反映。記録を最後に送る |
| 14 | 削除の後も、大きさの同じ gallery-dl の記録が古いまま残る | Codex | 反映。`--checksum` で送る |
| 15 | nixos-oci で `sudo` と `--target-host` が使えない | 両方 | 反映。nixos-gce と同じ設定を書く |
| 16 | nixos-oci に git がなく、`git push` が失敗する | Claude | 反映。git を入れる |
| 17 | nixos-oci に xsaved の checkout を作る手順がない | Codex | 反映。移行手順 3 に足した |
| 18 | 移行手順 2 で desktop が自分をビルダーに選び、confgen が止まる | Codex | 反映。`remote_build` を同じ変更で外す |
| 19 | 毎時の処理が、手で止めた `xsaved-frames` を起動し直す | Claude | 反映。タイマーも止める手順にする |
| 20 | nixos-oci の起動時に ML の推論が動く | Codex | 却下。desktop に限るのは取得と保存時の計算で、検索語の埋め込みの場所は未決定の項目だった。aarch64 に対応させる案も依頼に含まれる |

反映後の設計は、もう一度レビューにかけていない。`--ignore-existing`、一覧による削除、`ssh -F` は個別に試したが、組み合わせは実装のテストで確かめる。
