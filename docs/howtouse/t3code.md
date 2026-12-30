# T3 Code と pstack-t3

[T3 Code](https://github.com/pingdotgg/t3code) は、Claude Code や Codex などのエージェントをまとめて動かし、そのスレッドを Web・デスクトップ・スマホの画面に出すツールです。
[pstack-t3](https://github.com/creedants/pstack-t3) は、poteto の pstack（`$poteto-mode` などの作業手順スキル）を T3 Code 向けに移植したものです。T3 の中では、親のエージェントが子の作業を別のプロバイダ・別のモデルに任せられます（例：親は Claude、修正は Codex）。

T3 Code を使うユーザーには、固定した版の pstack-t3 の全スキルがユーザー単位で入ります。どのリポジトリや worktree でも、T3 の画面から直接 `$poteto-mode` を使えます。Hermes と、T3 の外で動く agy は、agents-private の `t3-pstack` スキルの手順で、同じスキルを使うスレッドを T3 に立てます。

## 入るもの

利用目的 `t3code` が入れる。`use_ai_agents` の右辺にあるので、AI エージェントを使う利用目的を選んだホストに入る。
`t3code` は、T3 Code 本体を入れる `t3code_standalone`（[t3code_standalone.home.nix](../../props/agents/t3code_standalone.home.nix)）に、自宅のモデル（[t3code.home.nix](../../props/agents/t3code.home.nix)）を足したもの。自宅につながらないホストでは [`t3code_standalone` だけを選ぶ](#自宅のモデルを使わないホストに入れる)。

- `t3`（llm-agents.nix の `t3code`）
- `t3code.service`（systemd のユーザーサービス）：`t3 serve --host 127.0.0.1 --port 3773` を常駐させる
- `t3code-desktop`（llm-agents.nix の `t3code-desktop`、[t3code_desktop.home.nix](../../props/agents/t3code_desktop.home.nix)）：常駐サーバーにつなぐデスクトップアプリ
- pstack-t3 の全スキル（[pstack-t3-catalog.nix](../../props/agents/pstack-t3-catalog.nix)）。スキルごとのリンクを、Claude Code 用は `~/.local/share/agent-skills/claude/<名前>`（`~/.claude/skills` の向け先、[スキルの置き場](./agent-config.md#スキルの置き場)）に、Codex 用は `~/.codex/skills/<名前>` に、Antigravity 用は `~/.gemini/config/skills/<名前>` に張る
- `~/.local/share/pstack-t3`：flake の入力 `pstack-t3` へのリンク
- `~/.config/pstack-t3` → 設定 repo の `pstack-t3/`：`$setup-pstack` が書く役割ごとのモデルの表（`roles.json`）を全ホストで共有する
- `pi`（llm-agents.nix の `pi`）と、`~/.pi/agent/` の `models.json`（`local-router` と `polystrata` の定義）、`extensions/local-loop-guard.ts`（[ループ防止](#pi-のループ防止)）
- `~/.config/opencode/opencode.json`：PolyStrata とフォールバックルーターの OpenCode プロバイダ定義
- `http://llm.home.arpa`：`service_host(local_llm)` のホストで動く PolyStrata とルーターへの経路（[ほかのホストから使う](./local-llm.md#ほかのホストから使う)）。`colab-glimmer` CLI は、そのホストにだけ入る

リポジトリごとの準備は要らない。pstack-t3 の `install.py` は使わない。

## 画面で使う

1. ブラウザで http://127.0.0.1:3773 を開く。初回はペアリングが要る。利用者自身が `t3 pair` を実行し、出た URL（5分有効）を開く。URL はログインの鍵なので、チャットやログに貼らない。
2. プロジェクトを選ぶ。まだないリポジトリや worktree は、画面から追加するか `t3 project add <path>` で登録する。
3. 新しいスレッドでモデルを選び、`$poteto-mode <相談や作業>` と送る。同じスレッドで、相談から実装・検証まで続けられる。

スキルは、プロバイダがセッションを始めるときに読み込まれる。switch の後は新しいスレッドを開く。

### デスクトップアプリで使う

アプリ一覧の「T3 Code (Beta)」か `t3code-desktop` で起動する。初回だけ、常駐サーバーとペアリングする。

1. 利用者自身が `t3 pair` を実行する。
2. アプリの **Settings → Environments → Add environment** を開き、出た Pairing URL を「Host」に貼る（コードの欄も埋まる）。

鍵は Secret Service（`org.freedesktop.secrets`）に保存されるので、動いていないと登録に失敗する。

スレッドはサーバーにあるので、ブラウザと同じものが出る。アプリを閉じても、実行中の作業は続く。

アプリの **Settings → Environments → Local environment** はオフのまま使う。オンにすると、アプリは常駐サーバーと同じ `~/.t3` で自分のサーバーを立てようとし、「This T3 home is unavailable」と出して終了する。そのときは `~/.t3/userdata/desktop-settings.json` に `"localEnvironmentEnabled": false` を書いて起動し直す。switch は、このファイルが無いときだけオフの設定を置く。

## 自宅のモデルを使わないホストに入れる

`t3code_standalone` は、`http://llm.home.arpa` への経路を入れない。会社 PC 向けの [local_ai_agents](./wsl.md#ローカルのモデルで-ai-エージェントを使う) が右辺に挙げている。単独でも選べる。

モデルは、ホストのファイルの `home-manager.users.<ユーザー>.local.llm.providers` に書く（[書き方](./wsl.md#ローカルのモデルで-ai-エージェントを使う)）。Pi と OpenCode が同じ宣言を読む。書かなければ、`~/.pi/agent/models.json` と `~/.config/opencode/opencode.json` は作られない。

`~/.config/pstack-t3` は、既定では設定 repo へのリンクになる。役割ごとのモデルをそのホストだけで決めるときは、`local.t3code.shareRolesWithRepo` を `false` にする。`local_ai_agents` は `false` にしている。リンクが無ければ、`$setup-pstack` はそのホストに `roles.json` を書く。

## Pi でローカルモデルを使う

`service_host(local_llm)` のホストで動く PolyStrata（Qwen4）と、Colab の Muse Glimmer 1.5 を優先する[フォールバックルーター](./local-llm.md)は、Pi から使う。

1. switch した後、`pi --list-models` に `local-router` と `polystrata` が出ることを確かめる。
2. `systemctl --user restart t3code` で T3 Code を再起動する。動いているスレッドは止まる。
3. T3 の画面の設定で、プロバイダ Pi を有効にする。
4. 新しいスレッドで Pi の `local-router/glimmer-or-qwen4` を選び、小さい修正を1つ頼んで、編集まで進むことを確かめる。
5. 作業者の役を Pi に変えるときは、`$setup-pstack` を実行する（[モデルの割り当て](#モデルの割り当て)）。

`models.json` と拡張は Nix store へのリンクなので、変えるときは [t3code.home.nix](../../props/agents/t3code.home.nix)（自宅のモデル）、ホストのファイルの `local.llm.providers`、[local-loop-guard.ts](../../props/agents/pi/local-loop-guard.ts) のどれかを編集して switch する。`~/.pi/agent` のほかのファイル（`settings.json`、`auth.json`、セッション）は Pi が自分で書く。

OpenCode のプロバイダ定義は、Pi を T3 の画面で確かめ終わるまでの移行用に残している。

### Pi のループ防止

ローカルのモデルは、同じファイルを読み直し続けて編集に進まないことがある。拡張 [local-loop-guard.ts](../../props/agents/pi/local-loop-guard.ts) は、ツールの結果を次のように変える。ツールの実行は止めない。

- 同じファイルの同じ範囲を繰り返し読み、中身が変わっていなければ、読み直しをやめて編集か計画に進むよう書き足す。そのファイルを編集したときと、Pi がコンテキストを圧縮したときに数え直す。
- 編集のない読み取り（`cat` や `grep` などの `bash` を含む）が続くと、編集するか、分かったことと詰まっている点を答えるよう書き足す。編集が成功したときと、新しい指示を受けたときに数え直す。
- 長すぎる `read` や `bash` の結果は、先頭と末尾を残して中を省き、省いた行数と続きの読み方を書く。

書き足した行は `[local-loop-guard` で始まるので、T3 の画面でツールの結果を開くと働いたことが分かる。拡張は、Pi で選んだすべてのモデルに働く。拡張なしで試すときは `pi --no-extensions` を使う。

## Hermes から使う

Hermes の `t3-pstack` スキルは、作業を `t3-pstack-run`（[t3-pstack-run.sh](../../props/agents/t3-pstack-run.sh)）で T3 Code に渡す。このコマンドは、`t3 project add` でプロジェクトを登録し、`t3 thread start <repo> '$poteto-mode <タスク>' --provider <instanceId> --model <slug> --wait --json` でスレッドを立てる。スキルはユーザー単位で入っているので、リポジトリへの導入は要らない。Hermes が立てたスレッドは画面の同じプロジェクトに出るので、利用者はそこから直接続けられる。

`--wait` は、完了で 0、失敗で 1、エージェントがユーザーの回答を待つと 2 で終わる。選択式の質問には CLI から答えられないので、画面で答える。

### 実行するホスト

`t3-pstack-run` は、T3 Code とリポジトリのあるホストで動かす。Hermes がどこで動いているかで、呼び方が変わる。

- `serve_hermes` の Hermes（`nixos-oci`）：T3 Code は `nixos-desktop` にある。Hermes は、[hermes_hands](./cli-tools/hermes-agent.md#サーバの-hermes-に手元の-pc-を操作させる) が登録した接続先を `device="desktop"` で選び、`nixos-desktop` の `t3-pstack-run` を実行する。
- `local_hermes` の Hermes（`nixos-work-wsl` など）：T3 Code も同じホストにあり、`device="desktop"` という選択肢はない。Hermes は `PATH` にある `t3-pstack-run` を手元で実行する。

### プロバイダとモデル

何も指定しなければ、`~/.config/pstack-t3/roles.json` で Claude に割り当てたモデルを使う。表に Claude の役がなければ、表にある最初のプロバイダとモデルを使う。
手元のモデルだけを使うホストでは、T3 のスレッドで `$setup-pstack` を実行し、[そのホストの表](#自宅のモデルを使わないホストに入れる)で役を Pi に割り当てる。その後は、指定なしで Pi が動く。割り当てる前に使うときは、`--provider pi --model <プロバイダ>/<モデルの ID>` を付ける。

### 設定 repo の呼び出しを切り替える

`t3-pstack` スキルと、agy が読む `gemini/GEMINI.md` は、設定 repo（agents-private）にある以前のスクリプトを呼んでいる。次の順で `t3-pstack-run` に切り替える。以前のスクリプトを先に消すと、Hermes と agy は T3 Code に作業を渡せなくなる。

1. T3 Code を使うホストをすべて switch する。それぞれのホストで `command -v t3-pstack-run` がパスを返すことを確かめる。
2. `hermes-skills/autonomous-ai-agents/t3-pstack/SKILL.md` を書き換える。`device` で `desktop` を選べるときだけ `device="desktop"` で実行し、選べないときは手元で実行する手順にする。どちらも `PATH` の `t3-pstack-run` を呼ばせる。
3. `gemini/GEMINI.md` の呼び出しを `t3-pstack-run` に変える。
4. `hermes-skills/autonomous-ai-agents/t3-pstack/scripts/t3-pstack-run.sh` を消す。

## モデルの割り当て

役割ごとのモデルを変えるときは、T3 のスレッドで `$setup-pstack` を実行する。結果は設定 repo の `pstack-t3/roles.json` に書かれ、[表を共有する](#自宅のモデルを使わないホストに入れる)全ホストで使われる。Codex にログインしていないホストでは、Codex の役は親と同じモデルに置き換わる。

Antigravity のモデルを役に割り当てるときは、推論量を `thought_level` で指定する。固定版の `$setup-pstack` の予算（`--budget`）は、このオプションを調整しない。

## 版を上げる・外す

```bash
nix flake update llm-agents   # t3 とデスクトップアプリ
nix flake update pstack-t3    # pstack-t3
```

switch すると、スキルのリンクは新しい版に置き換わり、なくなったスキルのリンクは消える。世代を戻すと、前の版のリンクに戻る。`use_ai_agents` から `t3code` と `t3code_desktop` を外して switch すると、カタログのリンクだけが消え、個人スキルは残る。

switch が `home-file-guard: … がすでにあるので` で止まったら、カタログと同じ名前の項目か、Home Manager が張ったのではない `~/.claude/skills` がある（エージェントが直接作ったスキル、手で張ったリンク、以前の `install.py` のリンクなど）。Home Manager はそれを `.bak` に退避して上書きするので、その前に止めている。中身を確かめ、名前を変えるか退避してから switch し直す。前の世代の Home Manager が張ったリンクは、そのまま置き換わる。

`… がリンクなので` で止まったら、`~/.claude`、`~/.local`、`~/.local/share`、`~/.local/share/agent-skills`、その下の `claude`、`~/.codex`、`~/.codex/skills`、`~/.gemini`、`~/.gemini/config`、`~/.gemini/config/skills` のどれかがリンクになっている。リンク先に書かないよう止めているので、実体のディレクトリにしてから switch し直す。

以前の手順で `install.py --project` を実行したリポジトリでは、`.claude/skills` と `.agents/skills` のリンクで古い版が選ばれることがある。ユーザー単位の導入確認には、旧リンクがない別のリポジトリを使う。既存のリンクを整理するときは、`.pstack/install-manifest.json` の記録と現在のリンク先が一致するものだけを外す。記録がないものや利用者が置き換えた項目には触れない。

pstack-t3 は T3 Code の Orchestrator V2（0.1.3 以降）を前提にしている。
