# エージェント設定の設計

使い方: [エージェント設定](../howtouse/agent-config.md)
実装: [codex_policy.nixos.nix](../../props/agents/codex_policy.nixos.nix)、[agent_links.nix](../../props/agents/agent_links.nix)、[agent_sync.nix](../../props/agents/agent_sync.nix)、[agent_sync.home.nix](../../props/agents/agent_sync.home.nix)、[同期スクリプト](../../props/agents/agent-sync.sh)、[pstack-t3 のカタログ](../../props/agents/pstack-t3-catalog.nix)

## 設定 repo の clone へ out-of-store symlink する

エージェントの設定は private な内容を含むので、公開している flake_public には置けない。
設定 repo を持たない人には何も影響しないように、clone の場所を持ち主の値（`hosts/owner.nix`）の `agent_config_root` から渡す。`agent_config` を選んだユーザーにだけ反映し、[agent_links.nix](../../props/agents/agent_links.nix) が組み立てた絶対パスからリンクを作り、`agent_checkout` が同じ場所を `private_repos` に書き込んで clone する。
flake_public が設定 repo について知るのは、`shared/`、`claude/`、`codex/` の分け方とファイル名だけにした。

退けた案と理由:

- 設定 repo を flake input にする: private な input があると、アクセス権のない人の `nix flake update` と `nix flake check` が失敗する。skill は頻繁に編集するので、編集のたびに commit、`nix flake update`、switch が要るのも合わない
- `~/.claude` を丸ごと symlink する: Claude Code が履歴やキャッシュを書き込むディレクトリなので、管理したいカテゴリだけをディレクトリごと張る。Claude Code が読む既知のカテゴリは最初から全部張り、repo にまだないものは dangling のままにする（Claude Code には「設定なし」に見える）
- 読み取り専用の `settings.json` や `config.toml` を生成する: `/model` などのアプリからの書き込みが失敗する

## 持ち主の GitHub の鍵を置かないホストは読み取り専用で追従する

`nixos-oci` ではエージェントが常に動いているので、持ち主の権限をすべて持つ GitHub の鍵を置かない。age 鍵も専用で、`secrets/secrets.yaml` を復号できない。
そこで `agent_config` の代わりに `follow_agent_config` を選ぶ。リンクと同期は `agent_config` と同じ部品を使い、clone の方法だけが違う。設定 repo だけを読める deploy key をそのホストで作り、15 分ごとに `git pull --ff-only` する。

代償として、設定 repo の内容はそのホストから読める。そのホストで Hermes が書いたスキルは `~/.hermes/skills` に残り、共有するには PC に写してコミットする。

## 他人が書いた上流は flake input で固定する

設定 repo のスキルと output style の一部は、改変しない公開の上流を使う。上流は flake input で固定し、[agent-upstreams.nix](../../overlays/agent-upstreams.nix) が `~/.local/share/agent-upstreams/<名前>` にまとめる。設定 repo の `external` はそこへの相対リンクで、設定 repo の中に store パスは入らない。

自分で書くスキルは頻繁に編集するので、switch なしで反映する。上流は編集せず、版もほとんど変えないので、switch を待っても困らない。

退けた案と理由:

- 設定 repo の Git submodule にする: `git clone` も `git pull` も中身を取得しない。2026-12-30 に、`nixos-oci` と `nixos-spin713` でリンク切れのまま気づかれずに残っているのを見つけた。Claude Code は、読めない output style をエラーにしない
- clone と pull に submodule の取得を足す: 手での clone、`follow-agent-config`、`clone-repos`、`pull-repos` の 4 か所で揃え続けることになる

## 設定 repo を `shared/`、`claude/`、`codex/` に分ける

どちらのエージェントが読むかで置き場所を決める。

- Claude Code は `AGENTS.md` を読まない。そこで `claude/CLAUDE.md` の先頭で `@../shared/AGENTS.md` を import し、Codex の `~/.codex/AGENTS.md` と同じファイルを読ませる。`@import` の相対パスは、symlink の置き場所ではなく実体のディレクトリを基準に解決される（2026-09-12 に、symlink にした `CLAUDE.md` の両方の候補に別の印を置いて `claude -p` で確かめた）
- Codex 0.153 は `~/.agents/skills/` から Claude Code と同じ形式の `SKILL.md` を読む。`~/.agents/skills` は `codex/skills/` に向け、共有の skill へはそこから相対リンクを張る。Codex 専用の skill は Claude からは見えない
- 共通の指示を repo の直下に置かないのは、Codex が cwd から上の `AGENTS.md` を project の指示としても読むため。直下に置くと、設定 repo を編集するセッションで global と project が同じファイルになる。直下の `AGENTS.md` と `CLAUDE.md` は repo の保守用に使う

## スキルは個人スキルと固定版のカタログを並べて読ませる

スキルの出どころは2つある。個人スキルの編集元は設定 repo の `shared/skills/`、pstack-t3 の全スキルの供給元は flake_public が固定した入力である。クライアントには両方を合わせて見せる。

- Claude Code 2.1.337 が名前空間なしでユーザー単位に読むスキルの置き場は `$CLAUDE_CONFIG_DIR/skills`（既定は `~/.claude/skills`）だけである。ほかはプロジェクトの `.claude/skills`、`--add-dir` で足したディレクトリ、プラグインになる（2026-12-16 にバイナリの文字列で確かめた）。プラグインのスキルには `<プラグイン>:` の名前空間が付く（公式文書による。実機では確かめていない）ので、`/poteto-mode` のような名前のまま使えない
- そこで `~/.claude/skills` を設定 repo ではなく `~/.local/share/agent-skills/claude`（実体のディレクトリ）に向ける。`agent-sync` が `shared/skills/<名前>` へのリンクを1つずつ張り、t3code を選んだユーザーには Home Manager がカタログのリンクを1つずつ張る。個人スキルのリンクは repo を直接指すので、ライブ編集はこれまでどおり効く。`shared/skills/synced` も1つの項目として張る
- Codex 0.172.0 は `~/.agents/skills` のほかに `$CODEX_HOME/skills`（`~/.codex/skills`）も読む（ソース名 `codex-home-skills`）。個人スキルの `~/.agents/skills` は設定 repo へのリンクのまま残し、カタログは `~/.codex/skills` に置く
- Antigravity のカタログは `~/.gemini/config/skills` に置く。T3 Code 0.1.17 は agy を専用のプロファイルで動かし、ユーザーのスキルとして `~/.gemini/config/skills` と `~/.gemini/antigravity-cli/skills` をそのプロファイルに登録する（`syncAntigravityUserSkillsConfig`）。`~/.gemini/config/plugins` は登録しないので、プラグインとして入れても T3 の候補に出ない
- 置き場は store のリンクと設定 repo のリンクが混ざるが、どちらも項目ごとのリンクなので、設定 repo の中に store パスを作らない。前の世代の `~/.claude/skills`（設定 repo へのリンク）を経由して書かないよう、`agent-sync` と Home Manager は新しい置き場のパスへ直接書く
- 名前が重なる項目は奪わない。`agent-sync` は、すでに何かがある名前には張らずに警告する。所有は自分で張ったリンクの名前の記録（`~/.local/state/agent-sync/claude-skill-links`）で判断し、記録にあり、今も `shared/skills/<同じ名前>` を指していて、その先が消えたリンクだけを消す。リンクの形が同じでも、記録にないもの（手で作ったもの）は消さない。利用者が置き換えた名前は、記録から外して以後は触らない
- [hosts/common.nix](../../hosts/common.nix) が `backupFileExtension` を設定しているので、Home Manager は管理していない項目を `.bak` に退避して上書きする。そこで `checkLinkTargets` の前の activation（`homeFileGuard`、`props/agents/home-file-guard.nix`）で、利用者のものがありうる target を調べる。`agent_sync` を使うユーザー全員の `~/.claude/skills` と、t3code を選んだユーザーのカタログの各項目が対象である。置き換えてよいのは、旧世代か、activation を再試行している新世代の `home-files` で同じ target を指すリンク（`$(readlink -e "$oldGenPath/home-files")/<target>` など）だけで、それ以外の実体やリンクがあれば switch を止める。Home Manager の `linkGeneration` がこの形でリンクを張る（固定版の `modules/files.nix`、`oldGenPath` と `newGenPath` は `modules/lib-bash/activation-init.sh`）。初回は旧世代がないので、何かあれば止まる。`/nix/store/*-home-manager-files/*` の形だけで判断すると、別の target を指す Home Manager のリンクや以前の `install.py` のリンクまで置き換えてしまう
- target の祖先（`.claude`、`.local`、`.local/share`、`.codex`、`.gemini` など）か、`agent-sync` の置き場や状態（`~/.local/state/agent-sync` と `claude-skill-links`）までの経路にリンクがあると、リンク先（設定 repo など）を読み書きしてしまう。どちらもその場合は止める。`agent-sync` は、置き場の経路なら個人スキルの部分を、状態の経路なら個人スキルと Claude Code の設定の部分を飛ばして失敗する
- `agent-sync` は、確かめた後に同じ名前が置かれる競合に備えて `ln -sT` でリンクを張る。同じ名前でディレクトリへのリンクが置かれていても、その中には張らずに失敗し、記録にも入れない。記録は1行ずつ読み、glob として展開しない
- Claude が `~/.claude/skills/<新しい名前>` に直接作ったスキルは、そのホストの新しい置き場に残り、設定 repo には入らない。ユーザーはこれをそのホストに残ってよいものとした。ほかのホストと共有したいスキルは、従来の手順どおり `shared/skills/` に足し、`agent-sync` が反映する
- pstack-t3 の `install.py` のユーザー導入は使わない。`~/.claude/skills` と `~/.agents/skills` の中にリンクを張るので、設定 repo の中に store パスができる

退けた案と理由:

- `~/.claude/skills` を設定 repo へのリンクのまま、カタログを中に張る: 設定 repo に store パスのリンクができ、他のホストや更新で壊れる
- pstack-t3 を Claude Code のプラグインにする: スキル名に名前空間が付き、端末と常駐サービスの両方に環境変数が要る
- Home Manager の `recursive` でカタログをファイルごとに張る: 項目が 847 個になり、スキルの単位でなくファイルの単位で管理することになる

## アプリが書き込むファイルは張らない

`~/.codex/config.toml` には、Codex が信頼済みディレクトリや選んだモデルを書き込む（[codex-subagents.md](./codex-subagents.md) で symlink を退けた）。
全マシン共通の設定は `/etc/codex/config.toml`（system 層）に、モデルごとの値はプロファイルに置く。

Codex は `~/.codex/rules/` の `*.rules` を全部読み、承認の「always allow」とネットワークの承認は `default.rules` にだけ追記する（`codex-rs/core/src/exec_policy.rs` の `DEFAULT_POLICY_FILE`、2026-09-12 の main）。
複数の規則に当たると最も厳しい決定が使われる。
そこで人が書く方針だけを `base.rules` として張り、`default.rules` は追跡しない。

`~/.claude/settings.json` も同じ理由で追跡しない（[Claude の方針](#claude-の方針は設定-repo-からユーザー設定へ反映する)）。

## モデルの違いはプロファイルに限る

Claude Code は `--settings <file>` をコマンドラインの層としてユーザー設定に重ね、Codex は `--profile <name>` で `~/.codex/<name>.config.toml` をユーザーの層に重ねる（0.153.4 で `CODEX_HOME` を分けて確かめた。`-c profile=<name>` では読まれない）。
モデルごとに変えたいのは系列と reasoning effort で、どちらも設定値なのでこの層に収まる。指示文は、分ける理由がないのでモデルで分けない。

- 起動は alias ではなく PATH 上の実行ファイルにする。alias とシェル関数は、IDE や他のツールからの起動に適用されない
- Codex の `--profile` は一回しか渡せない（`cannot be used multiple times`）。モデルに依らない private な設定を `base` プロファイルに置く案は成り立たない
- `CLAUDE_CONFIG_DIR` でモデルごとに `~/.claude` を分ける案は、セッションの履歴とプラグインまで分かれるので退けた

## モデル ID を書かず、起動時に系列から版を選ぶ

どの系列（Claude の Opus と Fable、Codex の Astra と sol）を使うかは起動コマンドで選び、系列の中の新しい版は、ユーザーもエージェントも設定を書き換えずに使う。

Claude Code は `opus`、`fable` のような別名を、インストールされている Claude Code が知る最新のモデルに解決する（2.1.287 の `claude --help`）。プロファイルには別名を書く。

Codex には系列を指す別名がない。0.160.0 の `codex debug models` の ID はどれも版を含み、古いモデルに付く `upgrade` も、新しい版の出ている `gpt-6-sol` で `null` だった。
そこで [codex-launch.py](../../props/agents/codex-launch.py) が起動のたびに一覧を読み、ID の版番号を数値として比べて最新版を選ぶ。

- 一覧の `priority` は使わない。Codex での用途は並び順と既定モデルの選択で（`codex-rs/models-manager/src/manager.rs` の `build_available_models`、tag `rust-v0.160.0`）、新旧の順を保証しない
- ID の形（`gpt-<版>-<系列>`）が変わると候補がなくなり、`codex-<系列>` は起動せずに止まる。そのときは `codex-launch.py` の規則を直す
- 子エージェントのモデルも `-c agents.default_subagent_model=...` で渡す。Codex は spawn でモデルが指定されず、役割の定義にも `model` がなければこの値を使う（`codex-rs/core/src/agent/child_config.rs` と `role.rs`、tag `rust-v0.160.0`）

退けた案と理由:

- 版を固定し、新しい版が出たら通知する: 書き換えの手作業が残る
- 素の `codex` を、モデルを足すラッパーに置き換える: codex-companion や `run.py` も `codex` を呼ぶので、`app-server` のようなサブコマンドにはモデルを渡さない区別を保守し続けることになる

## プロファイルの名簿は設定 repo のファイルから導く

名簿は設定 repo の `claude/profiles/*.json` と `codex/*.config.toml` そのものとし、`agent-sync` が実行時に読んで起動コマンドと Codex のリンクを作る。
flake_public にプロファイル名を並べると、設定 repo にファイルを足すたびに同じ名前を手で書き足すことになる。評価時に設定 repo を読む（flake input にする）と、評価と lock の更新に SSH 鍵が要る。
何をどこへ張るかは、ツールの仕様が変わったときにしか変わらないので、`agent_links.nix` が Home Manager の `home.file` を生成する。

- 起動コマンドは Nix の世代の外に置くので、世代を戻しても戻らない。起動コマンドが指す `claude` と `codex` の store パスは switch のたびに書き直す
- 起動コマンドには生成した印の行を入れ、印のあるファイルだけを後始末で消す。Codex のリンクは、設定 repo の `codex/` を指すものだけを消す
- 名前は英数字と `_`、`-` に限る。shell のメタ文字を含む名前は飛ばす
- 設定 repo の変更を見る path unit は Linux にしかない。macOS では、プロファイル名を足したり消したりしたら switch か `agent-sync` の実行が要る

## マシン固有の指示はシステム層に置く

設定 repo の指示は全マシンで同じファイルなので、マシンによって変わる指示を書く場所がない。
例として spin713 には「メモリや GPU を多く使う処理はまずデスクトップで実行できるか確かめ、できなければフリーズしないか概算してから手元で実行する」という指示が要る（[remote-build.md](./remote-build.md#spin713-では手元でビルドしないmax-jobs--0)）。

指示を書くのは [agent_offload_notes.nixos.nix](../../props/agents/agent_offload_notes.nixos.nix) で、ユーザーが自分用サーバで作業する利用目的（`program_on_home_server`）の右辺にある。`program_on_home_server` は `programming` を含むので、AI エージェントの手段の `codex_policy` も入る。
指示が要るかどうかは、重い処理を任せる自分用サーバがあるかで決まり、ホスト名では決まらない。そこで、ホストごとの本文ファイルにせず、利用目的から導くコンポーネントにした。
本文に書く接続名は、[hosts/purposes.dsl](../../hosts/purposes.dsl) の事実 `service_host(workspace)` から `agent_offload_notes` の `unsafe` 引数として受け取り、[ssh.nix](../../props/network/ssh.nix) で tailnet 接続名へ変換する。書き出し先の `/etc` はホスト全体の設定なので、ユーザーごとの値を含めない（[適用範囲](./purpose-config.md)）。

同じ本文を両方のエージェントのシステム層に書き出す。

- Claude Code: `/etc/claude-code/CLAUDE.md`。公式文書（[How Claude remembers your project](https://code.claude.com/docs/en/memory)、2026-09-24 に参照）が Linux の managed policy の指示ファイルとして挙げるパスで、「Managed policy CLAUDE.md files cannot be excluded」とある
- Codex: `/etc/codex/config.toml` の `developer_instructions`（0.154.0 にこのキーがある）。ユーザーの層とプロファイルはこのキーを設定していないので、system 層の値が使われる。`agent_offload_notes` が本文を `codex_policy` に書き込み、`codex_policy.nixos.nix` が config.toml を組み立てる

TOML では、テーブルの見出しの後に書いたキーはそのテーブルに入る。
そこで `codex_policy.nixos.nix` は `developer_instructions` を `[agents]` より前に連結し、値は `toJSON` で TOML の basic string にする。`toJSON` は Nix の `builtins.toJSON` を適用する。改行、バッククォート、日本語を含む本文が元に戻ることは [config-consistency](../../tests/invariants.nix) で確かめている。
両方のエージェントが実機でこの本文を読むかは、2026-09-24 の時点では確かめていない。

退けた案と理由:

- 共通の `shared/AGENTS.md` に「ホスト名が nixos-spin713 なら」と書く: マシンの事実が flake の外に散らばり、全マシンのエージェントが毎回その条件を読む
- home-manager が書き出したファイルを `claude/CLAUDE.md` から `@import` する: Codex には import がないので `~/.codex/AGENTS.md` を連結して生成することになり、設定 repo の指示を編集しても switch するまで反映されなくなる
- ホストのファイルの `agent_instructions` で本文ファイルを指定する: 指示が要るかどうかが利用目的ではなくホストの値の有無で決まり、`program_on_home_server` を外しても指示が残る

代償として、本文は Nix store を経由するので編集のたびに switch が要り、standalone home-manager の環境には入らない。
本文はどのホストでも同じで、ホストごとに変わるのは接続名だけになる。

## Claude の方針は設定 repo からユーザー設定へ反映する

`~/.claude/settings.json` には、Claude Code が `/model`、`/config`、`/plugin` のたびに書き込む。
残したい方針は設定 repo の `claude/settings.json` に置き、`agent-sync` が `~/.claude/settings.json` の同じキーへ反映する。
flake_public の機能が必要とする設定は、機能の側が `local.claude.settings.<機能>` で宣言し、`agent-sync` が設定 repo の設定と合わせる。翻訳のフックを設定 repo に置いていたときは、フックの `timeout` と claudish の待ち時間を2つの repo で合わせる必要があり、機能を選ばないホストのために `command -v` での確認も要った。

- 宣言したキーは、アプリの中の値より優先する（ユーザーの判断）。前回の反映の後にアプリの中で変わっていたキーは、警告してから上書きする
- 機能どうしが同じキーに違う値を宣言すると、評価を止める。機能と設定 repo が同じキーを持つときは、機能の動作に要る Nix の値を使う。`hooks` だけは、どちらの配列も残して並べる。個人のフックと翻訳のフックが同じイベントを使うため。設定 repo に残る以前の翻訳のフックは、Nix が同じイベントで翻訳を宣言したときだけ、コマンドの全文が一致するものを外す
- 設定 repo を clone していないホストでも、機能の設定は反映する
- 値がオブジェクトのキーは一段下のキーごとに管理し、ユーザーが `/plugin` で足したキーを残す。`~/.claude/settings.json` の配列は値ごと置き換える
- 前回反映したキーを `~/.local/state/agent-sync/` に記録し、Nix と設定 repo の両方から消えたものだけを消す
- どちらかの JSON が壊れていれば反映を止める。switch は止めない
- ユーザー設定は project の設定や `--settings` より優先度が低いので、プロジェクト側の設定で上書きされうる

退けた案と理由:

- `~/.claude/settings.json` を設定 repo へ直接リンクする: アプリの書き込みを、コミットのたびに diff で選り分けることになる
- 翻訳のフックを Claude Code のプラグインとして入れる: 上流の `hooks.json` は 60 秒で打ち切るので、GPU の順番を待てない
- `/etc/claude-code/managed-settings.json` を設定 repo へのリンクにする: managed settings はマシンの全ユーザーに掛かる組織向けの層で（[設定スコープ](https://code.claude.com/docs/en/settings)）、個人の checkout をマシン全体から参照することになる
- 毎回 `--settings` で重ねる: ラッパーを通さない起動（IDE など）に適用されない

既存の JSON に管理するキーだけを取り込む方式は、公開されている dotfiles でも chezmoi の `modify_` などで使われている。Claude Code に標準の方法はなく、この形はこのリポジトリの判断である。

## 見直す条件

- Claude Code が `AGENTS.md` を直接読むようになったら、`claude/CLAUDE.md` の import は要らない
- Codex がユーザーの層の指示ファイルに include やホスト別のファイルを入れたら、マシン固有の指示を `developer_instructions` から指示ファイルに移す
- Codex がユーザーの層の `config.toml` に include や複数のファイルを入れたら、モデルに依らない private な設定を設定 repo に置ける
- `--profile` を複数回渡せるようになったら、`base` プロファイルの案を考え直す
