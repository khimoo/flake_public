# 外部作業環境からの限定エージェント呼び出し（remote-agent-dispatch）

Web 版 Gemini（Tasks VM）などの外部環境から、Tailscale Funnel（通常の HTTPS/443）と 1 時間自動失効 HMAC トークンを経由して、`nixos-desktop` の `t3`（pstack）および `hermes` を `pomu` の記憶・スキル・T3 画面を共有したまま呼び出すための構成です。

実装: [remote_agent_dispatch.star](../../config/elements/remote_agent_dispatch.star) · [remote-agent-dispatch.py](../../modules/home-manager/dev/remote-agent-dispatch.py) · [policy.hujson](../../tailscale/policy.hujson)

## 前提・初回セットアップ（1 回だけ）

1. **Tailscale ACL で `tag:remote-agent-host` に Funnel を許可する**
   [tailscale/policy.hujson](../../tailscale/policy.hujson) の `nodeAttrs` に `funnel` 属性を定義し、GitOps（[.github/workflows/tailscale-acl.yml](../../.github/workflows/tailscale-acl.yml)）で適用します。Tailscale Admin Console の Machines で `nixos-desktop` に `tag:remote-agent-host` を付与しておきます。
2. **`nixos-desktop` で有効化して Funnel を開ける**
   - `config/hosts/nixos-desktop.toml` の `pomu` の `purposes` に `"remote_agent_dispatch"` を入れて rebuild すると、`remote-agent-dispatch.service`（`127.0.0.1:8785`）と `remote-agent-token` コマンドが入ります。
   - 外部から受け付けるときだけ（または常時）Funnel を有効化します：
     ```sh
     sudo tailscale funnel --bg 8785
     # 閉じるとき
     sudo tailscale funnel --bg 8785 off
     ```

## 使い方

1. 手元（`nixos-desktop`）で 1 時間自動失効トークンと接続 URL を発行する:
   ```sh
   remote-agent-token
   ```
2. 外部環境（Gemini VM）から `REMOTE_AGENT_URL` と `REMOTE_AGENT_TOKEN` を渡して実行する:
   ```sh
   REMOTE_AGENT_URL="https://nixos-desktop.<tailnet>.ts.net" \
   REMOTE_AGENT_TOKEN="<exp>.<sig>" \
   ~/gemini-dev/remote-dispatch.sh status
   ```

### リポジトリを直接編集する

`~/sagyo/<repo>` にある通常の Git チェックアウトを指定します。以下は Gemini VM での実行例です。

```sh
~/gemini-dev/remote-dispatch.sh read-file flake_public README.md 1 20
~/gemini-dev/remote-dispatch.sh git-info flake_public status
~/gemini-dev/remote-dispatch.sh apply-patch flake_public "$(cat change.patch)"
~/gemini-dev/remote-dispatch.sh run-cmd flake_public python3 tests/remote-agent-dispatch.py
```

- `read-file` は最大 256 KiB の UTF-8 ファイルから、1 始まりの両端を含む行範囲を `content` に返します。行番号を省くとファイル全体を返します。`..`、`.git`、シンボリックリンクを含むパスは拒否します。
- `git-info` は `status`、`diff`（HEAD からの差分）、`log`（直近 10 件）を返します。
- `apply-patch` はパッチ全体を 1 個の引数で受け取り、`git apply --check` に通った変更を作業ツリーに適用します。上限は 256 KiB です。
- `run-cmd` は `git status|diff|log`、`nix build`、`nix flake check`、`nix eval`、`bash scripts/check.sh`、`python3`、`ctest`、`cmake`、`rg`、`fd`、`ls` を受け付けます。引数は JSON の `argv` で個別に渡します。Bubblewrap 内ではホーム、ネットワーク、ホストの Nix デーモンにアクセスできません。実行中のリポジトリへの書き込みは一時領域に残り、終了時に破棄されます。ネットワークやデーモンが必要な Nix ビルドはホスト側で検証してください。

Git とコマンドの応答には `exit_code` と、標準出力・標準エラーを合わせた `output` が入ります。コマンドは 120 秒または出力が 256 KiB を超えると打ち切ります。

### T3 のプロバイダ・モデルを指定する

`t3-run` ではリポジトリ名の前に `--provider` と `--model` を指定できます。明示指定には `agents-private` の `t3-pstack-run.sh` が `4996275` 以降であることが必要です。

```sh
remote-agent-dispatch t3-run --provider codex --model gpt-6.2-sol flake_public "テストを確認して"
remote-agent-dispatch t3-run --preset sol flake_public "テストを確認して"
```

`--preset sol` はディスパッチャーが上の `--provider codex --model gpt-6.2-sol` に展開します。明示指定とは併用できません。何も指定しない場合は runner の既定値を使います。
リポジトリ名が `-` で始まるときは、その直前に `--` を置きます。HTTPS でも、`argv` 配列にオプション名と値を別々の要素として同じ順で渡します。

### 課金枠の使用率を確認する

`status` の JSON に `quotas` が含まれます。手元で課金枠だけを確認するには `remote-agent-dispatch quota` を実行します。
`quotas` には `claude`、`codex`、`agy` の 3 本があり、それぞれの `5h` と `weekly` に使用済みの割合 `used_pct`（0〜100）とリセット時刻 `reset_at`（ISO 8601、UTC）が入ります。取得できないフィールドは `null` になり、取得元の `source` と理由の `note` を参照できます。

| 課金枠 | 取得元 |
|---|---|
| `claude`（Opus 利用時） | Claude Code の `/usage` が使うアカウント共通の 5 時間・週間キャッシュ。Opus 専用の週間枠ではありません。30 分を過ぎたキャッシュや、すでにリセット時刻を過ぎた枠は使いません。必要なら Claude Code で `/usage` を開いて更新します。 |
| `codex`（sol 利用時） | `codex app-server` の `account/rateLimits/read` が返す Codex のアカウント枠。 |
| `agy`（Antigravity CLI） | 組み込みの `/usage` の JSON に含まれる Gemini の枠。Antigravity 内の Claude/GPT 用の枠は混ぜません。 |

## 設計

- **VM 内 Tailscale ではなく Tailscale Funnel（HTTPS/443）を使う**: Web 版 Gemini のサンドボックス VM は UDP 遮断と透過プロキシにより `tailscale up`（`ts2021` 制御プロトコル）が通らないため、通常の HTTPS POST で確実に到達できる Funnel 経由にする。
- **1 時間自動失効のローカル HMAC 鍵で認証する**: 署名鍵（`~/.local/state/remote-agent-dispatch/hmac.key`、`600`）は `nixos-desktop` 内に閉じ、外部環境へは期限付き署名トークンだけを渡す。
- **許可コマンドと非同期ジョブに絞る**: `status` / `quota` / `t3-run` / `hermes-run` / `job-status` / `job-log` / `t3-show` と上記のリポジトリ操作を受け付け、エージェントの実行はバックグラウンド化して `job_id` でポーリングする。
- **課金枠の取得を分離する**: 3 本を並列に取得し、Codex は 3 秒、Antigravity は 8 秒で打ち切ります。取得に失敗した枠があっても `status` は成功し、CLI の生出力や例外本文は応答やログに転送しません。
