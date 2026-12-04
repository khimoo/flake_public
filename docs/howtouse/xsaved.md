# X のいいね・ブックマークの保存と意味検索

X で「いいね」またはブックマークしたポストを、本文・画像・動画・引用元を含めてローカルに保存し、自然言語検索や類似ポストの検索を行えるようにします。
ツール本体には、プライベートリポジトリ [khimoo/xsaved](https://github.com/khimoo/xsaved) の本番用チェックアウト（`~/.local/share/xsaved-app`）を使用します。開発用チェックアウトは `~/sagyo/xsaved` に配置します。利用可能なコマンド一覧はリポジトリ本体の README を参照してください。
nixos-desktop の pomu 環境では、開発用チェックアウトのみが `clone-repos` の対象です。本番用チェックアウトの作成・更新手順は「[本番用チェックアウトの更新](#本番用チェックアウトの更新)」を、新規環境のセットアップ手順は [SSH 鍵の配布と private repo の clone](private-repo-clone.md) を、保存済みポストとデータベースの復元方法は「[バックアップ](#バックアップ)」をそれぞれ参照してください。

xsaved は二つのホストに分けて動かします。

- **取得と計算（nixos-desktop）**: pomu の `purposes` の `collect_xsaved` が、X からの取得、OCR、埋め込み、タグ付け、動画のフレームの計算を GPU で行い、結果をサーバーの DB に書きます。`xsaved_data` が `~/.local/share/xsaved` にデータ用ディスクの `data_subvolume`（`@xsaved`）をマウントします。X の Cookie はこのホストのブラウザ（今は Zen）にだけあります。
- **DB と検索とバックアップ（nixos-oci）**: pomu の `purposes` の `expose_services` と `serve_xsaved` が PostgreSQL と検索の門番を、`xsaved_web_resident` が検索の Web サーバーを、`xsaved_backup` が restic のバックアップを動かします。サーバーの `tweets/` は nixos-desktop から rsync で受け取った写しです。

値は各ホストの `[[users]]` の直後にある `[users.xsaved]` に書きます（[nixos-desktop.toml](../../config/hosts/nixos-desktop.toml)、[nixos-oci.toml](../../config/hosts/nixos-oci.toml)）。この表のないユーザーについて xsaved が有効になるとエラーになります。DB の名前はサーバーの表の `database` だけに書き、nixos-desktop は接続先と一緒にそこから読みます。
検索画面を開く側は、`grow_notes`、`programming`、`follow_communities` が `requires` に挙げる `use_xsaved` です。`collect_xsaved` と `use_xsaved` は、自分用サーバへ ssh で接続する手段の `find_home_server` を `requires` に挙げ、`expose_services` と `serve_xsaved` が有効なホストを接続先にします。`find_home_server` はホストを tailnet に参加させ、会社 PC の WSL で選ぶと評価が止まります（[wsl.md](../architecture/wsl.md)）。

設計ドキュメント: [X のいいねとブックマークの保存の設計](../architecture/xsaved.md)、[xsaved を Oracle Cloud と desktop に分ける設計](../architecture/xsaved-oci.md)

## 初回準備

### nixos-desktop のデータ置き場

データは SATA SSD の Btrfs サブボリューム `@xsaved` に保存します。
サブボリュームは自動作成されないため、事前に [disk-tiering.md の「新しい subvol の追加手順」](./disk-tiering.md#新しい-subvol-の追加手順) に従って作成してください。
`@xsaved` の作成手順は以下のとおりです。

```sh
sudo mkdir -p /mnt/sda && sudo mount /dev/sda1 /mnt/sda
sudo nix shell nixpkgs#btrfs-progs -c btrfs subvolume create /mnt/sda/@xsaved
sudo chown pomu:users /mnt/sda/@xsaved
sudo umount /mnt/sda
sudo nixos-rebuild switch --flake .#nixos-desktop
```

マウント設定に `nofail` オプションを指定しているため、サブボリューム作成前に switch や再起動を行ってもシステムのブートが阻害されることはありません。
作成前に switch や再起動を行った場合は、サブボリューム作成後に再起動するか、以下のコマンドで手動マウントしてください。

```sh
sudo systemctl start home-pomu-.local-share-xsaved.mount
```

いいねを取得したい X のアカウント名（`@` を除いた文字列）を、データディレクトリ内の `x-user` ファイルに書き込みます。
このリポジトリは公開されているため、アカウント名は Nix の設定ファイルに直接記述しないでください。

```sh
echo <アカウント名> > ~/.local/share/xsaved/x-user
```

いいねとブックマークの取得には、ブラウザのログイン情報（Cookie）を利用します。どのブラウザのプロファイルを読むかは、ホストの表 `[users.xsaved]` の `cookies_from_browser`（gallery-dl の `--cookies-from-browser` の値。既定は `firefox`）で決めます。nixos-desktop は Zen のプロファイル `firefox:/home/pomu/.config/zen/default` を読むので、Zen で X にログインしておいてください。ブラウザやプロファイルを変えたら、この値も変えます。ブックマークはログイン中のアカウントから取得されます。

最初に `xsaved` を実行した際、uv が Python 本体と依存パッケージをデータディレクトリへ自動でダウンロードします。また、`ocr`、`embed`、`tag` を初めて実行する際には、ROCm 版 PyTorch など（数 GB 程度）もあわせてダウンロードされます。nixos-oci の検索サーバーは、初回の起動で aarch64 の CPU 版 PyTorch（`ml-cpu`）をダウンロードします。
初回 `xsaved sync` の実行時はローカルにデータが存在しないため、いいね欄とブックマーク欄から、X の一覧で遡れる最古のポストまで取得します。
なお、ブックマークは公式アーカイブに含まれないため、X の一覧に表示されなくなった古いデータは取得できません（本体の `TODO.md` 参照）。

### nixos-oci の checkout

検索サーバーは nixos-oci の `~/.local/share/xsaved-app` の checkout を実行します。checkout がないと起動しません。
nixos-oci には GitHub の鍵を置かないので、nixos-desktop の本番用チェックアウトから `git push` で送ります。nixos-oci の checkout は、nixos-desktop と同じブランチ（`main`）を checkout した状態にします。

```bash
ssh oci-ts 'git init -b main ~/.local/share/xsaved-app && git -C ~/.local/share/xsaved-app config receive.denyCurrentBranch updateInstead'
git -C ~/.local/share/xsaved-app push oci-ts:.local/share/xsaved-app main
ssh oci-ts 'systemctl --user restart xsaved-web-server'
```

### バックアップの秘密（人が行う）

nixos-oci のバックアップは、`secrets/secrets.yaml` と別の暗号文 `secrets/xsaved-backup.yaml` から restic のパスワードと rclone の設定を読みます。受信者は今の鍵と nixos-oci 専用の age 鍵です。`secrets/secrets.yaml` の受信者に nixos-oci の鍵を足さないでください。自宅へログインする `lan_ssh_key` までクラウドの VM から読めるようになります。

1. nixos-oci で age 鍵を作り、公開鍵だけを控えます。秘密鍵は nixos-oci から出しません。

   ```bash
   ssh oci-ts 'mkdir -p ~/.config/sops/age && (umask 077; nix shell nixpkgs#age -c age-keygen -o ~/.config/sops/age/keys.txt)'
   ```

2. [.sops.yaml](../../.sops.yaml) の `keys` に公開鍵を `&oci` として足し、`creation_rules` の先頭（`secrets/[^/]+\.(yaml|...)` の規則より前）に次の規則を足します。sops は最初に一致した規則を使います。

   ```yaml
     - path_regex: secrets/xsaved-backup\.yaml$
       key_groups:
         - age:
             - *deploy
             - *oci
   ```

3. Google Cloud のコンソールで、nixos-oci 専用の OAuth クライアント（種類は「デスクトップ アプリ」）を作ります。同意画面の公開ステータスは「本番」にします。「テスト」のままだと、リフレッシュトークンが 7 日で切れます。
4. nixos-desktop で、そのクライアントの ID とシークレットを使って rclone の設定を作ります。scope は `drive.file` にし、リモート名は `gdrive-xsaved` にします。ブラウザでの認可が要ります。設定は一時ファイルに書き、`~/.config/rclone/rclone.conf` を変えないようにします。

   ```bash
   RCLONE_CONFIG=$(mktemp) nix shell nixpkgs#rclone -c sh -c 'rclone config create gdrive-xsaved drive client_id <ID> client_secret <シークレット> scope drive.file && cat "$RCLONE_CONFIG"; rm -f "$RCLONE_CONFIG"'
   ```

5. 暗号文を作り、`xsaved_restic_password`（新しく作った長いパスワード）と `xsaved_rclone_config`（手順 4 の出力全体。YAML の `|` で複数行の文字列にする）を書きます。

   ```bash
   nix shell nixpkgs#sops -c sops secrets/xsaved-backup.yaml
   git add .sops.yaml secrets/xsaved-backup.yaml
   ```

6. [nixos-oci.toml](../../config/hosts/nixos-oci.toml) の pomu の `purposes` に `"xsaved_backup"` を足して、同じコミットに入れます。暗号文がリポジトリにないうちに足すと、評価が「`secrets/xsaved-backup.yaml` がリポジトリにない」で止まります。

restic のリポジトリ（`gdrive-xsaved:xsaved-oci-backup`）は、最初の `xsaved-backup` が作ります。

## 使い方

```bash
xsaved search '鶏肉の焼き方'
xsaved search '鶏肉の焼き方' --source bookmarks
xsaved similar <ツイートID>
xsaved status
xsaved delete <ツイートID>
xsaved fetch likejs <公式アーカイブの like.js>
xsaved retry
```

`search` と `similar` は、デフォルトでいいねとブックマークの双方を検索対象とします。`--source likes` または `--source bookmarks` を指定することで、どちらか一方に絞り込んで検索することも可能です。
`xsaved delete` は、対象ポストがいいね・ブックマークのいずれであるかを問わず、ローカルに保存されたデータを完全に削除します。なお、X 上でいいねやブックマークを解除しても、ローカルの保存データが自動削除されることはなく保持されます。
`xsaved retry` は、取得に失敗した返信先や引用元、like.js 由来のいいね、欠落している画像や動画を再取得します。定期実行には含まれないため、`xsaved status` の `incomplete_media`（メディアが欠落しているポスト数）が増加した際などに手動で実行してください。

`xsaved` は nixos-desktop で実行します。nixos-oci の `xsaved` は `status`、`search`、`similar`、`serve` だけを実行し、ほかのサブコマンドは nixos-desktop で実行するよう案内して止まります。
nixos-desktop の `xsaved` は、DB に書く前に取得したファイルを nixos-oci へ rsync します（`xsaved-publish`）。nixos-oci に接続できないと、取得したファイルは手元に残り、DB には何も書かれません。次の実行で登録されます。
コマンド引数は xsaved の README に記載されている仕様と同様で、`python -m xsaved` を `xsaved` に置き換えてそのまま実行できます。
`xsaved-env` を引数なしで実行すると専用環境のシェルが起動し、引数を指定した場合はそのコマンドのみを環境内で実行します。

`xsaved` や定期実行処理は、本番用チェックアウト（`~/.local/share/xsaved-app`）のコードベースで動作します。開発用チェックアウト（`~/sagyo/xsaved`）を編集しても、そのままでは定期実行には反映されません。

### 本番用チェックアウトの更新

本番用チェックアウトは開発用チェックアウトから clone されたものであり、開発用の main ブランチの変更を取り込んで運用します。
開発用チェックアウトの main にコミットした後、nixos-desktop で `xsaved-update` を実行してください。

```bash
xsaved-update
```

`xsaved-update` は、nixos-desktop の定期実行を止め、実行中の取得や計算の完了を待ちます。次に nixos-oci でバックアップを取得して検索サーバーを止め、nixos-desktop の本番用チェックアウトで `git pull --ff-only` を実行し、同じコミットを nixos-oci の checkout へ `git push` します。最後に取り込んだコミットを表示して `xsaved migrate` を実行し、定期実行と検索サーバーを再開します（途中で処理が失敗した場合でも再開処理は行われます）。

新規のマシン環境では、`clone-repos` で開発用チェックアウトを配置した後に本番用チェックアウトを作成します。

```bash
git clone ~/sagyo/xsaved ~/.local/share/xsaved-app
```

## Web UI

ブラウザで <http://xsaved.home.arpa/> を開くと、ポストの検索や類似ポスト検索を利用できます。どの端末でも同じ URL で、xsaved を動かすホスト（今は nixos-oci）を移しても変わりません。
使う端末は、ホストの `purposes` に `use_xsaved` を書いて列挙します。xsaved の門番は、`use_xsaved` を選んだホストからの接続だけを通します（[../architecture/tailnet-web.md](../architecture/tailnet-web.md)）。
「検索対象」で「すべて」「いいね」「ブックマーク」を選択でき、この設定は「似たツイート」や「もっと表示」の検索条件にも引き継がれます。
検索を実行すると、ruri（本文＋OCR テキスト）、Qwen（本文＋OCR テキスト）、Qwen（画像・動画）、全文検索、PixAI タグの結果が、それぞれ独立した列に並んで表示されます。全文検索では、スペース区切りで AND 検索、`OR` 区切りで OR 検索が可能です。全文検索の対象には投稿者のユーザー ID（`@` 付き）や表示名も含まれます。
Qwen（画像・動画）の列では、動画から抽出したフレームも画像と同様に照合され、動画ポストは最も類似度の高いフレームのスコア順にランク付けされます。
PixAI タグの列では、画像や動画フレームに付与された作品名・キャラクター名のタグ（英語の Danbooru タグおよび日本語名などの別名）をもとに検索します。「ブルアカ ホシノ」のようにスペースで区切ると、指定したすべての語に合致するタグを持つポストが抽出されます。動画ポストは該当タグを含むフレームの割合が高いものほど上位に表示されます。
いずれの列でも、引用元の本文や画像がヒットした場合は、それを引用しているローカル保存ポストが表示されます。本文の列では保存ポストと引用元を個別にスコア比較しますが、全文検索では双方のテキストを結合して検索するため、検索ワードが別々のポストに分かれて含まれていてもヒットします。
検索結果の各ポストにある「似たツイート」ボタンをクリックすると、そのポストに類似した保存済みポストを、全文検索と PixAI タグを除く 3 つの列で横断検索できます。
各列は個別にスクロール可能で、「もっと表示」をクリックすることで続きを 20 件ずつ追加読み込みできます。古い検索結果の続きが取得できなくなった場合は、再度検索を実行してください。

Web サーバーは nixos-oci で常駐し、起動時に検索語の埋め込みモデルを CPU に読み込みます。読み込みが終わるまでの数分は、モデルを使う 3 列が使えません。
nixos-desktop の GPU を使う計算とは別のホストなので、計算の途中でも検索できます。新しく取得したポストは、nixos-desktop の `xsaved-process` が埋め込みを計算した後で、意味検索の列に出ます。

```bash
ssh oci-ts systemctl --user status xsaved-web-server
ssh oci-ts journalctl --user -u xsaved-web-server
ssh oci-ts systemctl status caddy tailnet-gate-auth
ssh oci-ts journalctl -u tailnet-gate-auth
```

URL スキームには `http://` を指定してください。
門番が通さなかった端末は、xsaved を動かすホストの `journalctl -u tailnet-gate-auth` に「denied」で出ます。手元の Caddy（`systemctl status caddy`）が動いていなければ、名前は自分自身へ向いたまま応答しません。
切り分けには、nixos-oci で `curl http://127.0.0.1:8765/` を実行します。
Web サーバーのポートは nixos-oci の `[users.xsaved]` の `web_port` で変更でき、門番の転送先も自動追従します。

## 定期実行

以下の systemd ユーザータイマーを設定しています。`xsaved-backup` の写し先は nixos-oci の `[users.xsaved]` の `backup_repository` で、この値がないと評価で止まります。

| タイマー | ホスト | 実行時刻 | 実行内容 |
|-------|------|------|-------------|
| `xsaved-sync` | nixos-desktop | 起動の 5 分後、その後 1 時間ごと | `xsaved sync`（いいね・ブックマーク欄、返信先や引用元の取得と登録） |
| `xsaved-process` | nixos-desktop | 起動の 15 分後、その後 1 時間ごと | `xsaved embed text` → `ocr` → `embed images` → `tag` → `tag-names` → `embed text`、モデルの送信、バックアップの新しさの確認 |
| `xsaved-backup` | nixos-oci | 毎日 6:00 | 写しのポストとデータベースを restic で同期（後述の「バックアップ」参照） |

nixos-desktop のユニットは、DB への転送（`xsaved-db-tunnel`）の準備ができるまで最大 2 分待ってから動きます。
`xsaved-process` は開始時にまず `xsaved-frames` を停止し、一連の処理が完了した後に再起動します。計算する対象がなければモデルを読み込まないので、毎時でも空振りの実行は数十秒で終わります。
`xsaved-frames` は、動画から抽出したフレームを 8 秒、4 秒、2 秒、1 秒間隔の順で段階的に埋め込み・タグ付けし、全フレームの処理が完了すると終了します。
新しい動画は、古い動画の細かい間隔での計算よりも優先して処理されます。
初回実行時はすべての動画を対象に計算するため、中断しなければ完了までに数日を要します。
残りのフレーム数は、`xsaved status` の `frames_without_qwen` および `frames_without_tags` で確認できます。

`xsaved-sync`、`xsaved-process`、`xsaved-frames` は起動時に毎回 `xsaved migrate` を実行するため、xsaved 本体のアップデートによってデータベーススキーマが変更された場合でも次回実行時に自動適用されます。
`xsaved-process` は途中のステップでエラーが発生しても後続の処理を継続し、最終的な終了ステータスとしてエラーを返します。nixos-oci の最後のバックアップの成功が 48 時間より前のときも失敗します。nixos-oci には画面がなく、バックアップの失敗の通知が見えないためです。
いずれかのタイマーが失敗した場合は、GUI セッションの通知デーモン（Quickshell ハブ）へエラー通知を送ります。GUI セッションがない場合はログを確認してください（[failure-notify.md](./failure-notify.md) 参照）。
nixos-desktop の pomu ユーザーは linger を有効化しているため、ログインしていない状態でもすべてのタイマーが稼働します。

```bash
systemctl --user list-timers 'xsaved-*'
journalctl --user -u xsaved-sync -u xsaved-process -u xsaved-frames -u xsaved-db-tunnel
xsaved status
```

新規取り込み件数が多い場合、`xsaved-process` の完了までに数時間かかることがあります。
GPU を使用する他のアプリケーションと競合した場合は、途中で停止しても問題ありません。
OCR や埋め込み計算は 1 件ごとに進捗が記録されるため、次回実行時は中断した箇所から再開されます。

ゲームなどで GPU を空けたいときは、`xsaved-process.timer` と `xsaved-frames` の両方を止めます。`xsaved-frames` だけを止めても、次の毎時の `xsaved-process` が終わるときに起動し直します。計算済みのフレームは保持されます。

```bash
systemctl --user stop xsaved-process.timer xsaved-process xsaved-frames
systemctl --user start xsaved-process.timer   # 再開する。次の xsaved-process が終わると xsaved-frames も動く
```

## バックアップ

nixos-oci の `xsaved-backup` が、写しのポスト（`tweets/`）、データベース全体のダンプ（`backup/xsaved.sql`）、埋め込みモデル（`huggingface/hub`）、バックアップ時点の flake_public および xsaved のコミット（`backup/revisions`）を、毎日 Google Drive 上の restic リポジトリ（`gdrive-xsaved:xsaved-oci-backup`）へ同期します。
バックアップは nixos-oci の `~/.local/share/xsaved/write.lock` を取ってから、ダンプ、restic の順に実行します。nixos-desktop からの rsync も同じロックを取るので、写している途中でファイルが入れ替わりません。
成功すると `backup/last-success` に時刻を書きます。
保持世代は日次 7 世代、週次 4 世代、月次 12 世代で、これらを超えた古い世代はバックアップ実行時に自動で削除されます。
nixos-desktop から写していた古いリポジトリ（`gdrive:xsaved-backup`）は、世代を残したまま更新を止めています。

リポジトリは restic によって暗号化されています。パスワードと rclone の設定は `secrets/xsaved-backup.yaml` にあり、switch 実行時に nixos-oci の `~/.config/xsaved/restic-password` と `~/.config/xsaved/rclone.conf` へ配置されます。
暗号文の受信者には今の age 鍵（Bitwarden にもある）が入っているので、nixos-oci が失われても、nixos-desktop で暗号文を復号すればパスワードを取り戻せます。

最新のバックアップから正常に復元できるかどうかは、nixos-oci の `xsaved-restore-check` で確認できます。
本番のデータやデータベースには影響を与えず、ダンプを一時的な PostgreSQL インスタンスに読み込んで件数や検索機能を検証します。あわせて、メディアファイルがすべてバックアップ内に存在することと、ランダムに抽出した 20 件のハッシュ値がデータベースと一致するかを確認します。
問題がなければ終了コード 0 で正常終了します。

```bash
ssh oci-ts xsaved-restore-check
```

バックアップの世代一覧を確認するコマンド（nixos-oci で実行）:

```bash
export RESTIC_REPOSITORY=rclone:gdrive-xsaved:xsaved-oci-backup RESTIC_PASSWORD_FILE=~/.config/xsaved/restic-password RCLONE_CONFIG=~/.config/xsaved/rclone.conf
nix shell nixpkgs#restic nixpkgs#rclone -c restic snapshots
```

nixos-desktop の `@xsaved` だけが壊れたときは、nixos-oci の写しから戻します。

```bash
systemctl --user stop xsaved-sync.timer xsaved-process.timer xsaved-sync xsaved-process xsaved-frames
rsync -a oci-ts:.local/share/xsaved/tweets/ ~/.local/share/xsaved/tweets/
systemctl --user start xsaved-sync.timer xsaved-process.timer
```

nixos-oci の DB まで失われたときは、nixos-oci で restic から戻し、空のデータベースへダンプを読み込みます。
定期実行の `xsaved migrate` が先に空テーブルを作成してしまうと、ダンプ投入時に競合が発生します。そのため、nixos-desktop のタイマーと実行中の処理を止めてから、既存テーブルを削除してリストアを行ってください。
`DROP OWNED BY` は実行ユーザーが所有するテーブルのみを削除し、NixOS 側で作成された拡張機能（extension）はそのまま保持されます。

```bash
# nixos-desktop
systemctl --user stop xsaved-sync.timer xsaved-process.timer xsaved-sync xsaved-process xsaved-frames
# nixos-oci（上の restic の環境変数を設定したうえで）
systemctl --user stop xsaved-backup.timer xsaved-web-server
nix shell nixpkgs#restic nixpkgs#rclone -c restic restore latest --target /
psql -h /run/postgresql -d xsaved -c 'DROP OWNED BY CURRENT_USER'
psql -h /run/postgresql -d xsaved -f ~/.local/share/xsaved/backup/xsaved.sql
systemctl --user start xsaved-backup.timer xsaved-web-server
# nixos-desktop
systemctl --user start xsaved-sync.timer xsaved-process.timer
```

リストア時に拡張機能へのコメント付与（`COMMENT ON EXTENSION`）に関する 2 行で `must be owner of extension` エラーが出力されますが、データの整合性に影響はありません。
ダンプデータには OCR テキストや埋め込みベクトルも含まれているため、リストア後に再計算を行う必要はありません。
nixos-desktop の `tweets/` が無事なら、restic から戻した `tweets/` の代わりに nixos-desktop から rsync してもかまいません。

## 環境内での挙動の変化

ライブラリ、PATH、`/etc`、`sudo` の挙動は、同じ buildFHSEnv で構成された [mimikopi-env](./cli-tools/mimikopi-env.md#環境内での変更点) と同様です。
設定される環境変数やデータディレクトリ内の配置構成については [xsaved-env](../../packages/xsaved-env/default.nix) を参照してください。

## トラブルシューティング

`@xsaved` がマウントされていない場合、処理を実行せずに以下のエラーを出力して停止します。

```text
xsaved-env: /home/pomu/.local/share/xsaved がマウントされていません。手順: docs/howtouse/xsaved.md
```

`findmnt /home/pomu/.local/share/xsaved` でマウント状態を確認し、サブボリューム自体が存在しない場合は「初回準備」の手順を実施してください。
サブボリュームは存在するもののマウントされていない場合は、前述の `systemctl start` コマンドでマウントを実行します。

`XSAVED_X_USER is not set` で停止した場合は、`x-user` ファイルを作成して対象アカウント名を記述してください。

データベースに接続できない場合は、nixos-desktop で `systemctl --user status xsaved-db-tunnel` を確かめ、nixos-oci で `systemctl status postgresql postgresql-setup` を確かめてください。転送は 15 秒ごとに再接続します。

取得が `publish failed: XSAVED_PUBLISH exited with ...` で止まった場合は、nixos-oci へ rsync できていません。`ssh oci-ts true` で接続を確かめてください。取得したファイルは手元に残り、次の実行で送られて登録されます。

`registered media files are missing or changed` で止まった場合は、nixos-desktop の登録済みのメディアが欠けたか変わっています。エラーに表示される `rsync` のコマンドで nixos-oci の写しから戻してください。

`xsaved embed` 実行時に `waiting for the GPU lock /run/xsaved-gpu.lock` と表示されて停止している場合は、他の `xsaved embed` プロセス（毎時の `xsaved-process` や別ユーザーによる実行）の完了を待機しています。
`systemctl --user status xsaved-process xsaved-frames` で、計算がバックグラウンドで動作していないか確認してください。
