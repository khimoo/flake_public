# Hermes Agent

Nous Research の Hermes Agent を `hermes` として入れ、ネイティブデスクトップアプリの Hermes Desktop も `hermes-desktop` として入れる。
作業の経験から手順をスキルとして書き足し、使いながら直す AI エージェントである。
パッケージは [llm-agents.nix](https://github.com/numtide/llm-agents.nix) の `hermes-agent` と `hermes-desktop` を使い、[tools.dsl](../../../props/agents/tools.dsl) と [hermes_desktop.home.nix](../../../props/agents/hermes_desktop.home.nix) が入れる。[use_ai_agents](../../../props/agents/agents.dsl) の右辺にあるので、AI エージェントを使う利用目的（`programming` など）を選んだユーザーに入る。

## 初回の設定

対話式のウィザードでモデルとプロバイダを選ぶ。

```bash
hermes setup
```

「ChatGPT or Codex Subscription」を選ぶと、ChatGPT か Codex のサブスクリプションで使える。後から選び直すときは `hermes model` を使う。
同じマシンで動かす Muse Glimmer 1.5 を使うときは、[ローカル LLM](../local-llm.md#hermes-から使う) の設定にする。
設定、認証情報、記憶は `~/.hermes/` に保存される（Nix store や Git には入れない）。スキル（`~/.hermes/skills/`）は [agent_links.nix](../../../props/agents/agent_links.nix) により設定リポジトリ（`agents-private`）配下の `hermes-skills/` へシンボリックリンクされる。

## 使う

```bash
hermes
```

デスクトップアプリはアプリ一覧の「Hermes」（[gui_apps.home.nix](../../../props/gui/gui_apps.home.nix) 経由で Wayland 有効化、`x-scheme-handler/hermes` を関連付け）またはコマンド `hermes-desktop` で起動する。設定やセッションは CLI と同じ `~/.hermes/` を共有する。Nix パッケージの `hermes-agent` にはアプリソースを含まないため、`hermes desktop` サブコマンドは使わない。

込み入った作業を終えたときや訂正を受けたときに、Hermes が手順を SKILL.md 形式のスキルとして `~/.hermes/skills/` に書く。何を学んだかは、このディレクトリを読んで確かめる。
既定では承認なしで書き込む。書き込みを承認制にするには、対話中に `/skills approval on` を実行する（`~/.hermes/config.yaml` の `skills.write_approval` が `true` になる）。

## やめる

`~/.hermes/` を消すと、設定、記憶、スキルが消えて初回の状態に戻る。
コマンドやデスクトップアプリを外すときは、[use_ai_agents](../../../props/agents/agents.dsl) の右辺から `hermes_agent`・`hermes_desktop` を除いて rebuild する。

## 版を上げる

リポジトリ内で、Claude Code・Codex と共通の input を更新する。

```bash
nix flake update llm-agents
```

[単体 build](../validation.md#対象別の確認手順) と `hermes --version` で確認し、[README の適用手順](../../../README.md) に従って rebuild する。

## 設計

### スキルだけ `agents-private/hermes-skills/` に隔離してリンクする

設定・認証情報・記憶は `~/.hermes/` に留め、スキル（`~/.hermes/skills/`）だけを [agent_links.nix](../../../props/agents/agent_links.nix) で `agents-private/hermes-skills/` へリンクする。
Claude Code と Codex が live symlink で読んでいる `shared/skills/` とはディレクトリを分けているため、Hermes が自動でスキルを書き足しても Claude Code や Codex の挙動には即座に影響せず、かつ他環境（Web 版 Gemini の Tasks VM 等）から `agents-private` 経由で Hermes のスキルを参照できる。
他のエージェントへ正式に展開したいスキルだけ `hermes-skills/` から `shared/skills/` へ昇格させる。

### 共通 input で版を固定する

取得元の選択とキャッシュの扱いは [AI エージェントの設計](../../architecture/unstable-packages.md#ai-エージェントは-llm-agentsnix-から取る) を参照。
