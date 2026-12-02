# T3 Code と pstack-t3

[T3 Code](https://github.com/pingdotgg/t3code) は、Claude Code や Codex などのエージェントをまとめて動かし、そのスレッドを Web・デスクトップ・スマホの画面に出すツールです。
[pstack-t3](https://github.com/creedants/pstack-t3) は、poteto の pstack（`$poteto-mode` などの作業手順スキル）を T3 Code 向けに移植したものです。T3 の中では、親のエージェントが子の作業を別のプロバイダ・別のモデルに任せられます（例：親は Claude、修正は Codex）。

Hermes と agy は、重いコーディング作業を agents-private の `t3-pstack` スキルの手順でここへ渡します。

## 入るもの

[t3code.star](../../config/elements/t3code.star) が入れる。`use_ai_agents` の `requires` にあるので、AI エージェントを使う利用目的を選んだホストに入る。

- `t3`（llm-agents.nix の `t3code`）
- `t3code.service`（systemd のユーザーサービス）：`t3 serve --host 127.0.0.1 --port 3773` を常駐させる
- `~/.local/share/pstack-t3`：flake の入力 `pstack-t3` へのリンク
- `~/.config/pstack-t3` → 設定 repo の `pstack-t3/`：`$setup-pstack` が書く役割ごとのモデルの表（`roles.json`）を全ホストで共有する

## 使う

画面はブラウザで http://127.0.0.1:3773 を開く。初回はペアリングが要る。トークンは `journalctl --user -u t3code` に出る。

リポジトリに pstack-t3 を入れ、スレッドを始める（`t3-pstack` スキルのスクリプトが同じことをする）。

```bash
python3 ~/.local/share/pstack-t3/scripts/install.py --project <repo> --harness claude,codex
t3 project add <repo>
t3 thread start <repo> '$poteto-mode <タスク>' --provider claudeAgent --model claude-opus-5-5 --wait --json
```

- `install.py --project` はリポジトリの `.agents/skills`・`.claude/skills` にリンクを張る。ユーザー全体の `~/.claude/skills` などには入れない（Alook の bot に影響するため）。
- `--wait` は、完了で 0、失敗で 1、エージェントがユーザーの回答を待つと 2 で終わる。選択式の質問には CLI から答えられないので、画面で答える。
- 役割ごとのモデルを変えるときは、T3 のスレッドで `$setup-pstack` を実行する。結果は設定 repo の `pstack-t3/roles.json` に書かれ、全ホストで使われる。Codex にログインしていないホストでは、Codex の役は親と同じモデルに置き換わる。

## 版を上げる

```bash
nix flake update llm-agents   # t3
nix flake update pstack-t3    # pstack-t3
```

pstack-t3 は T3 Code の Orchestrator V2（0.1.3 以降）を前提にしている。
