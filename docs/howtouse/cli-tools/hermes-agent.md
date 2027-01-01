# Hermes Agent

Nous Research の Hermes Agent を `hermes` として入れ、ネイティブデスクトップアプリの Hermes Desktop も `hermes-desktop` として入れる。
作業の経験から手順をスキルとして書き足し、使いながら直す AI エージェントである。
パッケージは [llm-agents.nix](https://github.com/numtide/llm-agents.nix) の `hermes-agent` と `hermes-desktop` を使い、[tools.dsl](../../../props/agents/tools.dsl) が入れる。[use_ai_agents](../../../props/agents/agents.dsl) の右辺にあるので、AI エージェントを使う利用目的（`programming` など）を選んだユーザーに入る。

## 初回の設定

対話式のウィザードでモデルとプロバイダを選ぶ。

```bash
hermes setup
```

「ChatGPT or Codex Subscription」を選ぶと、ChatGPT か Codex のサブスクリプションで使える。後から選び直すときは `hermes model` を使う。
同じマシンで動かす Muse Glimmer 1.5 を使うときは、[ローカル LLM](../local-llm.md#hermes-から使う) の設定にする。
設定、認証情報、記憶は `~/.hermes/` に保存される（Nix store や Git には入れない）。設定リポジトリ（`agents-private`）の `hermes-skills/` にあるスキルも、`skills.external_dirs` を通して読む（[設計](#hermes-が書くスキルを設定リポジトリと分ける)）。

## 使う

```bash
hermes
```

デスクトップアプリはアプリ一覧の「Hermes」（[gui_apps.home.nix](../../../props/gui/gui_apps.home.nix) 経由で Wayland 有効化、`x-scheme-handler/hermes` を関連付け）またはコマンド `hermes-desktop` で起動する。設定やセッションは CLI と同じ `~/.hermes/` を共有する。Nix パッケージの `hermes-agent` にはアプリソースを含まないため、`hermes desktop` サブコマンドは使わない。

込み入った作業を終えたときや訂正を受けたときに、Hermes が手順を SKILL.md 形式のスキルとして `~/.hermes/skills/` に書く。何を学んだかは、このディレクトリを読んで確かめる。
既定では承認なしで書き込む。書き込みを承認制にするには、対話中に `/skills approval on` を実行する（`~/.hermes/config.yaml` の `skills.write_approval` が `true` になる）。

## Claude のモデルで使う

プロバイダー「Claude Code」（`claude-cli`）を選ぶと、Claude Code が会話を受け持つ。`hermes model`、`/model`、Webapp のどれでも選べる。ログインは、Hermes を動かすホストで `claude auth login` を実行する。

```bash
hermes --provider claude-cli -m opus   # opus・sonnet・haiku・fable
```

- Claude Code を端末で使うときと同じ設定、フック、CLAUDE.md、ツール、サブスクリプションの枠で動く。Hermes の人格、記憶、スキルの一覧も Claude に渡る。
- コマンドの実行は、Hermes の承認ではなく Claude Code の自動モード（`--permission-mode auto`）が判断する。
- Hermes だけにあるツール（記憶の書き込み、過去の会話の検索、スマホの予定など）は使えない。使うときは、ほかのモデルに切り替える。
- 返信は、1 文字ずつではなく、書き終えたひとまとまりごとに表示される。

`nixos-oci` では、[translate_hermes](../../../props/agents/services.dsl) が返信を [Gemma 4 で日本語に書き直す](../local-llm.md#claude-の返信を日本語に書き直す)。

## Qwen の返信を書き直す

`translate_hermes` を選んだホストでは、Qwen（`local-qwen4` と `glimmer-or-qwen4`）の返信も、[Claude の返信と同じ claudish](../local-llm.md#claude-の返信を日本語に書き直す) が日本語に書き直す。元の返信がまず表示され、書き直しが済むと置き換わる。会話の履歴にも書き直した文が残る。

- GPU の順番を 24 時間近く待っても書き直せなければ、元の返信のままにする。待っている間、Hermes はその会話の次の発言に答えない。
- この待ち時間に合わせて、Hermes が動きのない会話を止めるまでの時間（`agent.gateway_timeout`）も 24 時間にしている。動きのないターンを 10 分で止める監視（`agent.turn_liveness`）は既定のままにし、書き直しの間はプラグインが 5 秒ごとに動いていることを知らせる。
- GPU には 1 つのモデルしか載らないので、書き直しの後の Qwen は、読み込み直す分だけ答え始めるのが遅い。
- `claudish-ctl off` で止め、`claudish-ctl on` で戻す。Claude の返信にも効く。
- サブエージェントと、aiboard の住人など、ほかのプロファイルの返信は書き直さない。

## 1 台の中だけで常駐させる

`local_hermes` を選ぶと、秘密も Tailscale も使わずに、Hermes の Gateway がそのホストの `hermes-agent.service` として常駐する。会話と cron が動き、Webapp は動かない。[nixos-work-wsl](../wsl.md#hermes-を使う) が選んでいる。

使うモデルのサーバーは、ホストのファイルの `local.hermes.providers` に書く（例: [nixos-work-wsl](../../../hosts/nixos-work-wsl/default.nix)）。書いたものが `hermes model` の選択肢に出る。
`local.hermes.defaultProvider` にその名前を書くと、既定のモデルになり、初回の設定が要らない。代わりに、`hermes model` と `hermes config set` では既定のモデルを変えられない。1 回だけ別のモデルを使うときは `hermes --provider <名前> -m <モデル>` とする。

- Hermes 1.0.6 は、コンテキストが 64,000 トークン未満のモデルでは会話を始めない（`agent/model_metadata.py` の `MINIMUM_CONTEXT_LENGTH`）。
- 自分用サーバの `serve_hermes` と同じ `/etc/hermes/config.yaml` を書くので、同じホストで両方を選ぶと評価が止まる。
- [控え](#控え)も毎日取る。

## 別の PC から開く

`use_hermes` を選んだ PC では、自分用サーバの Hermes への接続を switch 時に Hermes Desktop へ登録する。アプリのゲートウェイの選択で `oci` を選ぶと、サーバのプロファイル・セッション・スキルを使える。サーバでは [serve_hermes.home.nix](../../../props/agents/serve_hermes.home.nix) の `hermes-agent.service` が常駐する。

接続は tailnet の ssh の接続名（`ssh oci-ts`）を使うので、家でも外でも同じ登録で開ける。サーバは [hosts/purposes.dsl](../../../hosts/purposes.dsl) の事実 `service_host(hermes)` と `service_user(hermes)` で決まる。接続できるかは次で確かめる。

```bash
hermes machines test oci
```

- アプリは起動時にサーバの Hermes を開く。アプリの設定で変えても、次の switch でサーバに戻る。使っている間は、いつでもほかの接続に切り替えられる。
- 手元のエージェントには、サーバでのコマンド実行を許可しない。`hermes machines allow oci` で許可しても、次の switch で戻る。
- 登録できないとき、switch は警告を出して続く。同じ接続先を別の名前で登録しているときは、その接続を消してから switch し直す。

登録は [use_hermes.home.nix](../../../props/agents/use_hermes.home.nix) が行う。

### サーバの Hermes に手元の PC を操作させる

[hosts/purposes.dsl](../../../hosts/purposes.dsl) で `hermes_hands(<ホスト>, <ユーザー>)` を選ぶと、サーバの Hermes がその PC でコマンドを実行し、ファイルを読み書きできる。会話で「desktop の `~/sagyo/…` を直して」のように頼む。スマホからでも、その PC が起動していれば使える。

- Hermes は選んだユーザーとして入るので、そのユーザーにできることは全部できる。
- 鍵は Hermes 専用で、秘密鍵はサーバの `~/.ssh/id_hermes` にだけある。tailnet からの接続だけを受け付ける。
- 止めるときは、選択を消してその PC を switch する。急ぐときは、サーバで `hermes machines deny desktop` を実行する（次の switch で戻る）。
- 鍵を作り直すときは、サーバで `ssh-keygen -t ed25519 -f ~/.ssh/id_hermes` を実行し、公開鍵を [hosts/owner.nix](../../../hosts/owner.nix) の `hermes_public_key` に書いて両方を switch する。
- 操作できるのは端末とファイルだけ。ブラウザは次の節で足す。

### サーバの Hermes に手元の PC のブラウザを操作させる

[hosts/purposes.dsl](../../../hosts/purposes.dsl) で `hermes_browser(<ホスト>, <ユーザー>)` を選ぶと、Claude のモデルとの会話で、その PC に開いた専用の Brave を操作できる。普段の Brave とはプロファイルを分けてあり、ログインも拡張機能も共有しない。

1. その PC のランチャーで「Hermes のブラウザ」を開き、操作させたいサイトにだけログインする。銀行などにはログインしない。
2. 会話で「ブラウザで … を調べて」のように頼む。窓が閉じていれば、その PC の画面に開く。

- PC が起動していて、画面にログインしているときだけ使える。
- 購入・解約・送信などは頼まれたときだけするように指示してあるが、技術的には止めていない。
- 操作用のポートには、その PC とサーバで動くほかのプログラムも認証なしでつなげる。使わないときは窓を閉じる。
- ログインを消すときは、窓を閉じて `~/.local/share/hermes-browser` を消す。

### サーバの異常をスマホで受け取る

[hosts/purposes.dsl](../../../hosts/purposes.dsl) で `hermes_watch(<ホスト>, <ユーザー>)` を選んだサーバは、1 時間ごとに自分の異常（失敗したサービス、ディスク、控え、Webapp）を調べ、新しいものだけを通知する。通知を開くと、その会話で続きを頼める。

スマホの Hermes アプリで `oci` に接続し、設定の通知をオンにする。オンにするまでに見つかった異常は残り、オンにした後の回で届く。

```bash
echo テスト | hermes send -t push   # サーバで実行する。スマホに届けばよい
sudo systemctl start hermes-watch   # すぐに調べる
journalctl -u hermes-watch -u hermes-watch-investigate
```

「自動調査」の文は Web から集めた未確認の情報なので、直させる前に中身を確かめる（[設計](../../architecture/hermes-architecture.md#122-見張りhermes_watch)）。

### タスクを 1 件ずつ受け取る

サーバで `hermes_task_briefing`、手元の PC で `hermes_task_collect` を選ぶと、Hermes が Memex、Media Pinboard、Thunderbird のメールのタスクを預かり、毎日 8:30 と 18:30 に、次の一手まで下ごしらえした 1 件だけをスマホへ通知する。通知の会話で答えると、続けて次の 1 件が出る。

出す順と、送り直しを始める日数は、[hermes_task_briefing.home.nix](../../../props/agents/hermes_task_briefing.home.nix) の `order` と `remind_days` で決める。変えた値は、サーバに適用すると効く。

次の一手は、同じファイルの `models` のモデルが先頭から順に書く。手元の PC の `glimmer-or-qwen4` に頼み、PC が止まっているときや使える答えが返らないときは、Claude Code の `opus` に頼む。どちらも書けなければ、次の一手なしで通知する。Hermes の既定のモデルは使わない。

- `🛫` の日が来るまでは出さない。
- 期限の無いメールやカードも、判定が「至急」なら `remind_days` 日後が期限のものとして並べる。
- 返事をしていないタスクは、もう一度は通知しない。順が上のタスクが入ると、そちらを通知する。前の番号への返事も効く。
- 期限まで `remind_days` 日以内のタスクは、返事をするまで朝夕に通知する。PC が要るものも通知する。

| 返事 | 起きること |
|---|---|
| やった | Memex の行を `- [x] … ✅ 日付` にする。ボードのカードは外す |
| 待ち:理由 | Memex の行を `- [w] … (理由)` にする。行を `- [ ]` に戻すと、また順番に入る |
| あとで | 4 時間後（言った日時があればその時）に戻る |
| PCで | スマホの会話には出さない。PC の前では、スマホで済むものと合わせて、同じ順で出る |
| 不要 | Memex の行を `- [-]` にする。ボードのカードは外す |

Memex で直接チェックした行と、手で外したカードも、済んだものとして扱う。やることを会話で話すと、単発の用事は Hermes だけが覚え、手順のあるものは `LifeState/Action/` か `LifeState/Admin/` のノートになる。

メールは Thunderbird の検索用の索引（Gloda）から読むだけで、Thunderbird の中は変えない。受信トレイと「要対応」「学校」「選考」「金」のフォルダに 7 日以内に届いた未返信のメールを、`gemini-decide` が 1 通につき 1 度だけ判定し、用のありそうなスレッドをタスクにする。

- Thunderbird で返信するか、メールをほかのフォルダへ移す（アーカイブ、削除など）と、次に揃えたときに閉じる。「やった」「不要」でも閉じる。
- 閉じたタスクは、同じスレッドに新しいメールが届くと戻る。
- 判定は 1 回に 15 通まで、新しいメールから順に進める。判定に失敗したら、その回はそこで止める。残りは次に揃えるときに判定する。
- Hermes は返信の文面を用意するだけで、送信しない。

PC とは 1 時間ごとと、答えた直後に揃える。PC が眠っていても答えられ、起きたときに反映する。

PC のモデルは 1 件に 1 分ほどかかるので、サーバは 1 時間ごとに、スマホと PC のそれぞれで次に出る 3 件を先に下ごしらえする。

```bash
hermes-task list                                # サーバで実行する。残りのタスクと、書き戻せなかった変更
hermes-task next --offer --push --force-remind  # サーバで実行する。いま一番上の 1 件を、送った後でももう一度送る
systemctl --user start hermes-task-prep         # サーバで実行する。すぐに下ごしらえする
systemctl --user start hermes-task-collect      # PC で実行する。すぐに揃える
journalctl --user -u hermes-task-collect        # PC で実行する。揃えられなかった理由
```

- 新しく使うときは、サーバを先に switch する。PC の収集は、サーバの `hermes-task` が無いと失敗する。
- 答える前に Memex の行を書き換えたときや、同じ文の行が 2 つあるときは、書き戻さずに、1 週間のあいだ `hermes-task list` の最後に出す。その行は手で直す。
- `🔁` の付いた繰り返しのタスクは Obsidian で完了にする。Hermes から完了にすると、次回の行ができない。
- `LifeState/Action/` と `LifeState/Admin/` のノートは、下ごしらえと相談に使うため、本文の写しをサーバの `~/.local/state/hermes-task-triage/` に置き、`models` のモデルと、会話で選んだモデルに渡す。
- メールの差出人、件名、添付の名前、本文の冒頭は、判定のために Gemini API へ送る。タスクになったものはサーバの同じ場所に置き、同じモデルに渡す。
- 読むフォルダを変えるときは、[hermes_task_collect.home.nix](../../../props/agents/hermes_task_collect.home.nix) の `runtimeEnv` に `THUNDERBIRD_ACTION_FOLDERS`（`,` 区切り）を足す。受信トレイは常に読む。

動作は [hermes-task.py](../../../props/agents/hermes-task.py) と [hermes-task-collect.py](../../../props/agents/hermes-task-collect.py)、返事の扱い方はスキル [hermes-task-skill.md](../../../props/agents/hermes-task-skill.md) が決める。

### 控え

`hermes-backup.timer` が毎日 5 時に `~/.local/state/hermes-backup/` へ 7 日分を残す。同じディスクにあるので、`nixos-oci` を失うと一緒に失う。戻すときは、Gateway を止めて入れ直す。

```bash
systemctl --user stop hermes-agent
hermes import --force ~/.local/state/hermes-backup/<控え>.zip
systemctl --user start hermes-agent
```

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

### Hermes が書くスキルを設定リポジトリと分ける

Hermes が新しく書くスキルと同梱のスキルは `~/.hermes/skills/`（実体のディレクトリ）に入れ、設定リポジトリの作業ツリーには入れない。
共有するスキルは `agents-private/hermes-skills/` に置き、`~/.hermes/config.yaml` の `skills.external_dirs` で読ませる。この項目は、`agent-sync` が [hermes-external-skills.py](../../../props/agents/hermes-external-skills.py) から `hermes config set` を呼んで足す。Hermes を入れたユーザーには、`config.yaml` がまだなくても作る。

- Hermes 1.0.6 は `skills.external_dirs` を利用者の `config.yaml` からだけ読む（`agent/skill_utils.py` の `get_external_skills_dirs`）。`/etc/hermes/config.yaml` に置いても効かず、`hermes config set skills.external_dirs` が拒まれるようになる。
- 同じ名前のスキルは `~/.hermes/skills/` が優先される。`external_dirs` の置き場どうしで名前が重なると、Hermes はどちらも読み込まない。
- 分かれるのは新しいスキルだけである。Hermes が `external_dirs` にある既存のスキルを直すと、設定リポジトリの作業ツリーに書かれる。自動の整理（curator）は `external_dirs` のスキルを消さない（`tools/skill_manager_guards.py`）。

`shared/skills/` とは分けているので、Hermes 用のスキルは Claude Code や Codex には見えない。他のエージェントへも展開したいスキルだけ `hermes-skills/` から `shared/skills/` へ昇格させる。

### Claude は Claude Code に丸ごと任せる

[hermes-claude-cli](../../../props/agents/hermes-claude-cli/__init__.py) は、Hermes の 1 回の要求を Claude Code の 1 回のターンにする。会話の続きは Claude Code のセッションが持ち、Hermes は表示した文だけを持つ。書き直した日本語を Claude に読ませないためでもある。

Claude Code は、返答した後も 10 分は開いたままにし、次の発言をそのまま渡す。10 分を過ぎた後や、前の返答に戻ったとき、モデルなどの設定を変えたとき、返答を止めたときは、その返答までのセッションを複製して開き直す。会話は失われない。

Claude が作業の途中で書いた文は、ツールの呼び出しと一緒に「思考済み」の欄に入れる。返答の欄には、最後の返答だけを出す。

- 上流のプラグイン `claude-subscription-directsdk` は使わない。`claude -p` を設定、フック、ツールなしで動かし、ツールは Hermes が実行するので、`claudish` もスキルも効かない（Hermes 1.0.6 で確認）。
- 同梱のプロバイダー `anthropic` は、サーバでは [auth.adopt_external_logins](../../../props/agents/serve_hermes.nixos.nix) で止める。Claude Code のログインを借りて API を直接呼び、追加の料金になる。
- 会話のタイトルなどの裏方の要求には、ツールも設定も渡さない。Hermes が端末を渡さない要求で、Claude Code が端末を使えないようにするため。

### タスクの待ち行列はサーバだけが書く

待ち行列（`tasks.db`）はサーバの `hermes-task` だけが書き、Memex とボードは PC の `hermes-task-collect` だけが書く。互いの変更は ssh で渡し、PC が眠っている間の変更は待ち行列に残す。`hermes-task-collect` は、残った変更を反映してから写しを送る。順を逆にすると、答えたばかりのタスクが未完了として戻る。

Memex のタスクは、行番号ではなくパスと文のハッシュで見分ける。ノートに段落を足しても同じタスクのままで、文を書き換えると、前のタスクは済み、新しいタスクが入ったものとして扱う。

### 下ごしらえの答えは、ラベルだけをコードブロックに入れる

Qwen の答えは、サーバの Hermes で claudish が日本語に書き直す。claudish は JSON とコードブロックを書き換えないので、次の一手を JSON に入れると、崩れた日本語がそのまま残る。

別のモデルへの切り替えに `fallback_providers` を使わないのは、普通の会話のモデルまで変わるため。

### メールは読むだけにし、本文はツールのないモデルに渡す

メールの本文は他人が書くので、命令が紛れ込む。下ごしらえをする Hermes にはツールを渡さず（`-t no_mcp`）、本文に従っても下書きを間違えるだけで済むようにする。Hermes 1.0.6 は `none` のような知らない名前を断るので、別の名前に変えるときは、下ごしらえが動くことを確かめる。通知に載る件名と下書きは、ツールを使える会話にも入る。

メールのタスクは、Gloda の会話の番号で見分ける。Thunderbird が索引を作り直すと番号が変わり、開いていたタスクは閉じ、未返信のスレッドは済みにしたものも含めて新しいタスクになる。

### 共通 input で版を固定する

取得元の選択とキャッシュの扱いは [AI エージェントの設計](../../architecture/unstable-packages.md#ai-エージェントは-llm-agentsnix-から取る) を参照。
