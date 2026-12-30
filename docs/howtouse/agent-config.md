# エージェント設定（Claude Code / Codex）

Claude Code と Codex のユーザー設定（共通の指示、スキル、Claude の settings / output style、Codex の実行ポリシーなど）は、専用の設定リポジトリ（`agents-private`）で一元管理しています。
`~/.claude/`、`~/.codex/`、`~/.agents/` からローカルの設定リポジトリへシンボリックリンクを貼る構成にしているため、リポジトリ内のファイルを編集するだけで switch を実行することなく即座に変更が反映されます。Claude Code のスキルだけは、個人スキルと pstack-t3 のカタログを並べた `~/.local/share/agent-skills/claude` を経由します（[スキルの置き場](#スキルの置き場)）。Hermes は、設定リポジトリの `hermes-skills/` を追加のスキルの置き場として読みます。

設計: [エージェント設定の設計](../architecture/agent-config.md)

## 設定ファイルの配置場所

設定リポジトリ内のディレクトリ構成は以下のとおりです。

```
<agentConfigRoot>/
├── shared/
│   ├── AGENTS.md             # 全プロジェクト共通の指示。Codex は ~/.codex/AGENTS.md として参照し、Claude は claude/CLAUDE.md 内の @import で読み込む
│   └── skills/<name>/        # 共通スキル（agent-sync が ~/.claude/skills の向け先に1つずつリンク）
├── claude/
│   ├── CLAUDE.md             # ~/.claude/CLAUDE.md。冒頭で @../shared/AGENTS.md をインポート
│   ├── settings.json         # 全体方針。agent-sync が Nix の機能の設定と合わせて ~/.claude/settings.json へ同期
│   ├── profiles/<name>.json  # claude-<name> で上書き適用するプロファイル
│   └── hooks/ output-styles/ agents/ commands/
└── codex/
    ├── skills/               # ~/.agents/skills に反映。Codex 専用スキルおよび ../../shared/skills/<name> へのリンク
    ├── <name>.config.toml    # codex-<name> で上書き適用するプロファイル
    └── rules/base.rules      # ~/.codex/rules/base.rules。手動で記述する実行ポリシー
├── hermes-skills/            # Hermes だけが読むスキル（~/.hermes/config.yaml の skills.external_dirs）
├── gemini/GEMINI.md          # ~/.gemini/GEMINI.md。Antigravity CLI（agy）が全プロジェクトで読む指示
├── external                  # ~/.local/share/agent-upstreams へのリンク。他人が書いた上流のスキルと output style
└── pstack-t3/                # ~/.config/pstack-t3 に反映。pstack-t3 の役割ごとのモデルの表（t3code.md）
```

- **共通指示と個別指示**: 両エージェント共通の指示は `shared/AGENTS.md` に、Claude Code 固有の指示は `claude/CLAUDE.md` の import 文より下に記述します。
- **スキルの共有**: 共通スキルを Codex でも利用する場合は、`codex/skills/<name>` から `../../shared/skills/<name>` への相対シンボリックリンクを作成します。
- **各種リソースの作成場所**: スキル、エージェント、カスタムコマンド、output style は `~/.claude/` 配下ではなく設定リポジトリ側に作成してください。エージェントなどはカテゴリ別ディレクトリがシンボリックリンク化されているため、`~/.claude/` 配下に直接作成したファイルもリポジトリ側に保存されます。ただしスキルは例外で、`~/.claude/skills/` に直接作成したものはそのホストにだけ残ります。
- **各種機能設定**: フックや `enabledPlugins`、`extraKnownMarketplaces`、`outputStyle`、`language`、`env` などの設定は `claude/settings.json` に記述します（詳細は [Claude の同期方針](#claude-の同期方針) を参照）。
- **マシン固有・プロジェクト固有設定**: マシン固有の指示は設定リポジトリではなく [ホスト設定](#マシン固有の指示) に記述します。特定プロジェクト固有の設定値は、対象プロジェクト内の `.claude/settings.local.json` や `.codex/` に配置してください。

以下のファイルは各ツールによって動的に書き込まれるため、設定リポジトリの Git 管理対象外としています。

- `~/.claude/settings.json`: `/model`、`/config`、`/plugin` などの実行結果が書き込まれます。恒常的に利用するプラグイン設定は `claude/settings.json` に手動で転記してください。
- `~/.codex/config.toml`: 信頼済みディレクトリや選択されたモデルが記録されます。全マシン共通の設定は `/etc/codex/config.toml`（[codex-subagents.md](./codex-subagents.md) 参照）に、モデルごとの設定はプロファイルに記述します。
- `~/.codex/rules/default.rules`: 承認プロンプトで「always allow」を選択した際に追記されます。永続的なルールとして維持したい行は `base.rules` に移動してください。なお、`base.rules` で定義された `forbidden` や `prompt` が、`default.rules` の `allow` によって緩和されることはありません。

Claude Code や Codex が新しい種別の設定ディレクトリを読み込むようになった場合は、[agent_links.nix](../../props/agents/agent_links.nix) のリンク一覧に対象を追加して switch を実行してください。
なお、これらの設定は Nix の世代をロールバックしても以前の状態には戻らないため、設定リポジトリの Git 履歴を用いて復元します。

## 他人が書いた上流を足す・更新する

設定リポジトリの `external/<名前>` は、このリポジトリの flake input です。設定リポジトリは、ホームから2階層下（`~/sagyo/agents-private` など）に置いてください。`external` のリンクが相対パスのためです。

- **足す**: [flake.nix](../../flake.nix) に `flake = false` の input を足し、[agent-upstreams.nix](../../overlays/agent-upstreams.nix) の一覧に同じ名前を書いて switch します。その後、設定リポジトリから `external/<名前>/…` へリンクします。
- **更新する**: `nix flake update <名前>` を実行して switch します。[週に一度の更新 PR](./validation.md#github-actions-で依存を更新する) にも含まれます。上流の文章はエージェントへの指示になるので、マージする前に上流の差分を読んでください。

## スキルの置き場

`~/.claude/skills` は `~/.local/share/agent-skills/claude`（実体のディレクトリ）を指します。中身は次の3種類です。

- `shared/skills/<name>` へのリンク：`agent-sync` が1つずつ張ります。リンク先が設定リポジトリなので、スキルの編集は即座に反映されます。`shared/skills/` にスキルを追加すると、path unit が `agent-sync` を実行してリンクを張り、削除するとリンクを外します。
- pstack-t3 のカタログへのリンク：T3 Code を使うユーザーにだけ、Home Manager が張ります（[t3code.md](./t3code.md)）。
- Claude Code が直接作ったスキル：そのホストに残り、`agent-sync` は触りません。ほかのホストでも使うなら `shared/skills/` へ移します。

Hermes が作るスキルは、そのホストの `~/.hermes/skills`（実体のディレクトリ）に入ります。設定リポジトリの `hermes-skills/` は、`agent-sync` が `~/.hermes/config.yaml` の `skills.external_dirs` に足すので、Hermes はそこも読みます。ほかのホストでも使うスキルは `hermes-skills/` へ移します。

Codex の個人スキルは、これまでどおり `~/.agents/skills`（設定リポジトリの `codex/skills/`）から読みます。pstack-t3 のカタログは `~/.codex/skills` に入ります。Antigravity には個人スキルを配らず、カタログだけが `~/.gemini/config/skills` に入ります。

`agent-sync` が個人スキルのリンクを外すのは、名前が `~/.local/state/agent-sync/claude-skill-links` に記録され、今も `shared/skills/<同じ名前>` を指し、その先が消えた場合だけです。記録にないリンクや、別の場所を指すように変更したリンクは残します。

- 同じ名前の項目がすでにあると、警告を出してそのスキルを張りません。項目を置き換えた後に `shared/skills/` 側に同名のスキルが戻った場合も同じです。
- `agent-sync --dry-run` で、張る・外す予定のリンクを確認できます。
- `~/.local/share/agent-skills/claude` か、ホームまでのその祖先（`~/.local` など）がリンクになっていると、何も張らずに失敗します。リンク先の設定リポジトリなどに書かないためです。
- `~/.local/state/agent-sync` か、その祖先か、`claude-skill-links` がリンクになっている場合も、個人スキルと Claude Code の設定を反映せずに失敗します。実体のディレクトリやファイルに戻してから `agent-sync` を実行し直します。
- `~/.hermes` がリンクになっていると、Hermes の設定を変えずに失敗します。`~/.hermes/config.yaml` だけがリンクなら、リンクを残してリンク先のファイルに足します。
- switch が `home-file-guard: … がすでにあるので` で止まったら、Home Manager が張ったのではない `~/.claude/skills`（実体のディレクトリや手で張ったリンク）があります。Home Manager はそれを `.bak` に退避して上書きするので、その前に止めています。中身を `shared/skills/` などへ移してから switch し直します。前の世代の Home Manager が張ったリンクは、そのまま置き換わります。

初めて switch すると、`~/.claude/skills` の向け先が設定リポジトリから新しいディレクトリに変わります。前の世代に戻すと、`~/.claude/skills` は設定リポジトリを指す状態に戻ります。新しいディレクトリは残りますが、Claude Code からは読まれなくなります。

## モデル系列を指定して起動する

設定リポジトリ内に `claude/profiles/<name>.json` を配置すると `claude-<name>` コマンドが、`codex/<name>.config.toml` を配置すると `codex-<name>` コマンドがそれぞれ利用可能になります。
プロファイルや設定ファイルには特定のバージョン番号を含まないモデル ID を指定します。これにより、該当系列の新しいバージョンがリリースされた場合でも、設定変更なしで自動的に最新版が適用されます。

- **Claude プロファイル**: `~/.claude/settings.json` に対する差分として適用されます。そのため、`model`（`opus`、`fable` などのエイリアス）や `effortLevel` など、変更対象の項目のみを記述します。
- **Codex プロファイル**: 起動時に `codex debug models` を参照し、ID が `gpt-<版>-<name>` に一致するモデルの中から最新バージョンを自動選択します。一致するモデルが存在しない場合は起動しません。なお、子エージェントのモデルを指定せずに起動（spawn）した場合は、最新版の `sol` が使用されます。
- **デフォルトコマンド**: 標準コマンド（`claude` および `codex`）も引き続き利用可能で、プロファイル非適用の状態で起動します。

起動用コマンドは `agent-sync` により `~/.local/share/agent-launchers/bin` 配下へ自動生成されます。
同期処理は switch 実行時や、Linux 環境において設定リポジトリの `claude/profiles/`、`claude/settings.json`、`codex/`、`hermes-skills/`、`shared/skills/` 内のファイルが更新されたタイミングで自動実行されます。手動で実行したい場合は `agent-sync`（`--dry-run` を指定すると事前確認が可能）を実行してください。
生成されたコマンドへの PATH は、設定適用後に新しく開いたログインセッションから有効になります。
プロファイルファイルを削除すると、対応する起動コマンドやシンボリックリンクも連動して削除されます。なお、ファイル名に使用できる文字は英数字、`_`、`-` のみです。それ以外の文字を含むファイルは、警告を出力してスキップされます。

注意点:

- `claude-<name> --resume` は過去の会話履歴（transcript）に記録されたモデルを再利用します。セッション再開時にモデルを変更したい場合は、明示的に `--model` を指定してください。
- Codex は存在しないプロファイル名が指定されても警告を出さずに無視します（バージョン 0.153.4 時点）。プロファイルの適用状態は、TUI 上に表示されるモデル名や `codex-<name> exec --json` の出力結果で確認してください。
- Codex の `--profile` オプションは `codex features` などの管理系サブコマンドには適用されず、`CODEX_HOME` を変更して起動した場合にも反映されません。また、happy は `codex app-server` を直接起動するためプロファイルの適用対象外です。
- TUI 上でモデルをデフォルトとして保存すると、`~/.codex/config.toml` にバージョンが固定された `model` が書き込まれます。

## マシンへの導入とアンインストール

### 導入手順

1. 設定リポジトリを clone します（[private-repo-clone.md](./private-repo-clone.md) による自動化も可能です）。
2. [owner.nix](../../hosts/owner.nix) の `agent_config_root` にホームディレクトリからの相対パスを指定します。自動 clone を利用する場合は `agent_config_repo` にリポジトリ URL も指定してください。

   ```nix
   agent_config_root = "sagyo/agents-private";
   agent_config_repo = "git@example.org:user/agents-private.git";
   ```

3. 対象ホストの設定（[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択）において、該当ユーザーに AI エージェントを利用する目的（右辺に `use_ai_agents` を含む `programming` など）が含まれていることを確認し、switch を実行します。`use_ai_agents` により `agent_config` が取り込まれます（同一定義を AI エージェントを利用する各ホストで共有します）。

T3 Code を使う場合、管理外の `~/.claude/skills` やカタログと同名の項目があると、Home Manager が退避や上書きをする前に処理が止まります。[T3 Code の手順](./t3code.md) に従って中身を確認してください。

### 持ち主の GitHub の鍵を置かないホストへの導入

常駐サーバー（`nixos-oci`）では、`use_ai_agents` の代わりに `follow_agent_config` を選びます。設定リポジトリは読み取り専用の deploy key で読み、15 分ごとに `git pull --ff-only` で更新します。
clone するまで、更新の timer は何もしません。

1. そのホストで鍵を作ります。秘密鍵はそのホストの外に出しません。

   ```sh
   ssh-keygen -t ed25519 -N "" -C agents-private@nixos-oci -f ~/.ssh/id_agents_private
   ```

2. 公開鍵を GitHub に読み取り専用で登録します。`gh` にログインした PC で実行します。

   ```sh
   gh repo deploy-key add id_agents_private.pub -R khimoo/agents-private -t nixos-oci
   ```

3. そのホストで clone します。接続名 `github-agents-private` は switch するまで使えないため、初回だけ鍵を直接指定します。

   ```sh
   GIT_SSH_COMMAND='ssh -i ~/.ssh/id_agents_private -o IdentitiesOnly=yes' \
     git clone git@github.com:khimoo/agents-private.git ~/sagyo/agents-private
   git -C ~/sagyo/agents-private remote set-url origin git@github-agents-private:khimoo/agents-private.git
   ```

4. `~/.claude/skills` に実体のディレクトリがあれば、中身を確かめて移してから switch します。

更新に失敗したときは `systemctl --user status follow-agent-config` で原因を確かめます。Hermes がそのホストで書いたスキル（`~/.hermes/skills`）を共有するときは、PC の設定リポジトリに写してコミットします。

### アンインストール手順

設定を解除する場合は、以下の手順を実施します。

1. カタログだけを外す場合は `use_ai_agents` の右辺から `t3code` と `t3code_desktop` を外します。T3 Code 自体も外れます。設定リポジトリとの連携も解除する場合は `agent_config` も外します。この定義を変えると、同じ利用目的を選んでいる全ユーザーに影響します。
2. 設定リポジトリを使う構成がなくなった場合だけ、`hosts/owner.nix` から `agent_config_root` と、指定していれば `agent_config_repo` を削除します。
3. switch を実行します。

`t3code` と `t3code_desktop` だけを外した場合はここで終了です。設定リポジトリとの連携も解除すると、Home Manager が管理するリンクと `agent-sync` の unit は消えますが、生成済みの起動コマンド、個人スキルや Codex プロファイルのリンク、`~/.claude/settings.json` に反映された設定値は残ります。`~/.local/share/agent-skills/claude` には端末固有のスキルもあるため、一括削除せず、記録とリンク先を照合して不要なリンクだけを外してください。
これらを含めて完全に削除する場合は、Claude Code と Codex を終了したうえで以下のクリーンアップコマンドを実行してください（`<root>` は解除した `agentConfigRoot` のパスに置き換えます）。

```sh
rm -r ~/.local/share/agent-launchers
find ~/.codex -maxdepth 1 -type l -name '*.config.toml' -lname '<root>/codex/*'          # 削除対象の確認
find ~/.codex -maxdepth 1 -type l -name '*.config.toml' -lname '<root>/codex/*' -delete
(umask 077; jq --slurpfile p ~/.local/state/agent-sync/claude-managed-paths.json 'delpaths($p[0])' \
  ~/.claude/settings.json > ~/.claude/settings.json.new)
mv ~/.claude/settings.json.new ~/.claude/settings.json
rm -r ~/.local/state/agent-sync

```

## マシン固有の指示

自分用サーバで作業するホスト（spin713）では、負荷の大きい処理をサーバ側で実行するよう、Claude Code と Codex のシステム層に指示を設定します。
指示の本文は [agent_offload_notes.nixos.nix](../../props/agents/agent_offload_notes.nixos.nix) に定義されています。本文内に記載される接続名は、[hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `service_host(workspace)` から受け取って導出されます。

1. [hosts/purposes.dsl](../../hosts/purposes.dsl) の `select` に `program_on_home_server(<ホスト>, <ユーザー>)` を追加します（`program_on_home_server` は、`use_ai_agents` を内包する `programming` と、`agent_offload_notes` を右辺に含みます）。
2. switch を実行します。本文は Nix store を経由して配置されるため、`agent_offload_notes.nixos.nix` の内容を編集するたびに switch が必要です。

設定内容は、Claude Code では `/etc/claude-code/CLAUDE.md`、Codex では `/etc/codex/config.toml` の `developer_instructions` 項目として反映されます。
※ 本機能は NixOS ホストのみが対象であり、macOS のスタンドアロン Home Manager 環境には適用されません。

反映確認手順:

- **Claude Code**: `/context` コマンドを実行し、**Memory files** に `/etc/claude-code/CLAUDE.md` が含まれていることを確認します。
- **Codex**: `grep developer_instructions /etc/codex/config.toml` で内容が書き出されていることを確認したうえで、対話セッションで「このマシン固有の指示を要約して」と質問し、期待どおりの応答が得られるか確認します。

## Claude の同期方針

設定リポジトリの `claude/settings.json` に定義された各キーは、`agent-sync` により `~/.claude/settings.json` へ反映されます。Linux 環境ではファイルを保存すると自動で同期が実行され、次回のセッションから適用されます。

このリポジトリの機能が必要とする設定は、Nix の `local.claude.settings.<機能>` で宣言します。例えば [返信の翻訳](local-llm.md#claude-の返信を日本語に書き直す) は、フックを宣言します。`agent-sync` は、この設定と設定リポジトリの設定を合わせて反映します。Nix 側の変更は switch で反映されます。

- **フックの合成**: 同じイベント（`PreToolUse` など）のフックは、Nix のフックの後に設定リポジトリのフックを並べ、両方を実行します。Nix がフックを宣言したユーザーでは、設定リポジトリに残っている古い翻訳のフック（`claudish-hook` と `plamo-translate-hook`）の呼び出しを除き、翻訳を二重に実行しません。
- **同じキーの優先順位**: フック以外で同じキーがあれば、Nix の値を使います。
- **設定リポジトリがない場合**: Nix の設定だけを反映します。以前に設定リポジトリから反映したキーは外れ、clone し直すと戻ります。
- **上書き動作**: Nix か設定リポジトリで定義されているキーの値は、その内容で上書きされます。CLI やアプリ内から一時的に変更しても次回同期時に定義された値へ復元され、前回同期時からの変更が検知された場合は警告が出力されます。
- **オブジェクト型キーのマージ**: オブジェクト型の値を持つキー（`enabledPlugins`、`env`、`hooks` など）は、配下のプロパティ単位でマージされます。そのため、`/plugin` コマンドなどで一時的に追加した「どちらにも定義されていないキー」はそのまま保持されます。
- **キーの削除**: Nix と設定リポジトリのどちらからもキーがなくなると、`~/.claude/settings.json` 側からも該当キーが削除されます。なお、どちらでも一度も定義されていないキー（`model` や `theme` など）には影響しません。
- **エラーハンドリング**: いずれかの JSON ファイルが構文エラー等で破損している場合、同期処理は安全に中断され、`~/.claude/settings.json` への書き込みは行われません（switch コマンド自体は失敗せず継続します）。
