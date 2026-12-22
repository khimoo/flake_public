# T3 Code と pstack-t3

[T3 Code](https://github.com/pingdotgg/t3code) は、Claude Code や Codex などのエージェントをまとめて動かし、そのスレッドを Web・デスクトップ・スマホの画面に出すツールです。
[pstack-t3](https://github.com/creedants/pstack-t3) は、poteto の pstack（`$poteto-mode` などの作業手順スキル）を T3 Code 向けに移植したものです。T3 の中では、親のエージェントが子の作業を別のプロバイダ・別のモデルに任せられます（例：親は Claude、修正は Codex）。

T3 Code を使うユーザーには、固定した版の pstack-t3 の全スキルがユーザー単位で入ります。どのリポジトリや worktree でも、T3 の画面から直接 `$poteto-mode` を使えます。Hermes と、T3 の外で動く agy は、agents-private の `t3-pstack` スキルの手順で、同じスキルを使うスレッドを T3 に立てます。

## 入るもの

[t3code.home.nix](../../props/agents/t3code.home.nix) が入れる。`use_ai_agents` の右辺にあるので、AI エージェントを使う利用目的を選んだホストに入る。

- `t3`（llm-agents.nix の `t3code`）
- `t3code.service`（systemd のユーザーサービス）：`t3 serve --host 127.0.0.1 --port 3773` を常駐させる
- pstack-t3 の全スキル（[pstack-t3-catalog.nix](../../props/agents/pstack-t3-catalog.nix)）。スキルごとのリンクを、Claude Code 用は `~/.local/share/agent-skills/claude/<名前>`（`~/.claude/skills` の向け先、[スキルの置き場](./agent-config.md#スキルの置き場)）に、Codex 用は `~/.codex/skills/<名前>` に、Antigravity 用は `~/.gemini/config/skills/<名前>` に張る
- `~/.local/share/pstack-t3`：flake の入力 `pstack-t3` へのリンク
- `~/.config/pstack-t3` → 設定 repo の `pstack-t3/`：`$setup-pstack` が書く役割ごとのモデルの表（`roles.json`）を全ホストで共有する
- `~/.config/opencode/opencode.json`：ローカル PolyStrata（`8080`）とフォールバックルーター（`8082`）の OpenCode プロバイダ定義
- `llm-fallback-router.service`（`127.0.0.1:8082`）と `colab-glimmer` CLI（[ローカル LLM](./local-llm.md)）

リポジトリごとの準備は要らない。pstack-t3 の `install.py` は使わない。

## 画面で使う

1. ブラウザで http://127.0.0.1:3773 を開く。初回はペアリングが要る。利用者自身が `t3 pair` を実行し、出た URL（5分有効）を開く。URL はログインの鍵なので、チャットやログに貼らない。
2. プロジェクトを選ぶ。まだないリポジトリや worktree は、画面から追加するか `t3 project add <path>` で登録する。
3. 新しいスレッドでモデルを選び、`$poteto-mode <相談や作業>` と送る。同じスレッドで、相談から実装・検証まで続けられる。

スキルは、プロバイダがセッションを始めるときに読み込まれる。switch の後は新しいスレッドを開く。

同じマシンで動かす PolyStrata（Qwen4）および Colab Muse Glimmer 1.5 優先のフォールバックルーター（`llm-fallback-router.service` / `colab-glimmer`）は、OpenCode のプロバイダとして使う（[ローカル LLM](./local-llm.md#opencode-と-t3-code-から使う)）。

## Hermes から使う

Hermes の `t3-pstack` スキルは、`t3 project add` でプロジェクトを登録し、`t3 thread start <repo> '$poteto-mode <タスク>' --provider <instanceId> --model <slug> --wait --json` でスレッドを立てる。スキルはユーザー単位で入っているので、リポジトリへの導入は要らない。Hermes が立てたスレッドは画面の同じプロジェクトに出るので、利用者はそこから直接続けられる。

`--wait` は、完了で 0、失敗で 1、エージェントがユーザーの回答を待つと 2 で終わる。選択式の質問には CLI から答えられないので、画面で答える。

## モデルの割り当て

役割ごとのモデルを変えるときは、T3 のスレッドで `$setup-pstack` を実行する。結果は設定 repo の `pstack-t3/roles.json` に書かれ、全ホストで使われる。Codex にログインしていないホストでは、Codex の役は親と同じモデルに置き換わる。

Antigravity のモデルを役に割り当てるときは、推論量を `thought_level` で指定する。固定版の `$setup-pstack` の予算（`--budget`）は、このオプションを調整しない。

## 版を上げる・外す

```bash
nix flake update llm-agents   # t3
nix flake update pstack-t3    # pstack-t3
```

switch すると、スキルのリンクは新しい版に置き換わり、なくなったスキルのリンクは消える。世代を戻すと、前の版のリンクに戻る。`use_ai_agents` から `t3code` を外して switch すると、カタログのリンクだけが消え、個人スキルは残る。

switch が `home-file-guard: … がすでにあるので` で止まったら、カタログと同じ名前の項目か、Home Manager が張ったのではない `~/.claude/skills` がある（エージェントが直接作ったスキル、手で張ったリンク、以前の `install.py` のリンクなど）。Home Manager はそれを `.bak` に退避して上書きするので、その前に止めている。中身を確かめ、名前を変えるか退避してから switch し直す。前の世代の Home Manager が張ったリンクは、そのまま置き換わる。

`… がリンクなので` で止まったら、`~/.claude`、`~/.local`、`~/.local/share`、`~/.local/share/agent-skills`、その下の `claude`、`~/.codex`、`~/.codex/skills`、`~/.gemini`、`~/.gemini/config`、`~/.gemini/config/skills` のどれかがリンクになっている。リンク先に書かないよう止めているので、実体のディレクトリにしてから switch し直す。

以前の手順で `install.py --project` を実行したリポジトリでは、`.claude/skills` と `.agents/skills` のリンクで古い版が選ばれることがある。ユーザー単位の導入確認には、旧リンクがない別のリポジトリを使う。既存のリンクを整理するときは、`.pstack/install-manifest.json` の記録と現在のリンク先が一致するものだけを外す。記録がないものや利用者が置き換えた項目には触れない。

pstack-t3 は T3 Code の Orchestrator V2（0.1.3 以降）を前提にしている。
