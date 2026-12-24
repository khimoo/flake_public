# 外部作業環境からのリモート操作窓口（remote-agent-dispatch）

Web 版 Gemini（Tasks VM）などの外部環境から、Tailscale Funnel（通常の HTTPS/443）と 1 時間自動失効 HMAC トークンを経由して、`nixos-desktop` のコマンド実行（バックグラウンド実行含む）およびファイル読み書きを行うための薄い HTTP 窓口です。課金枠確認コマンド `agent-quota` もあわせて導入します。

実装: [remote_agent_dispatch.home.nix](../../props/agents/remote_agent_dispatch.home.nix) · [remote-agent-dispatch.py](../../props/agents/remote-agent-dispatch.py) · [agent-quota.py](../../props/agents/agent-quota.py) · [policy.hujson](../../props/network/tailnet-policy.hujson)

## 前提・初回セットアップ（1 回だけ）

1. **Tailscale ACL で `tag:remote-agent-host` に Funnel を許可する**
   [props/network/tailnet-policy.hujson](../../props/network/tailnet-policy.hujson) の `nodeAttrs` に `funnel` 属性を定義し、GitOps（[.github/workflows/tailscale-acl.yml](../../.github/workflows/tailscale-acl.yml)）で適用します。Tailscale Admin Console の Machines で `nixos-desktop` に `tag:remote-agent-host` を付与しておきます。
2. **`nixos-desktop` で有効化して Funnel を開ける**
   - [hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `remote_agent_dispatch(nixos-desktop, pomu)` を入れて rebuild すると、`remote-agent-dispatch.service`（`127.0.0.1:8785`）・`remote-agent-token`・`agent-quota` が入ります。
   - Funnel を有効化します（窓口が閉じている間は、外部には 502 が返るだけです）：
     ```sh
     sudo tailscale funnel --bg 8785
     # 閉じるとき
     sudo tailscale funnel --bg 8785 off
     ```

## 使い方

1. 手元（`nixos-desktop`）で 1 時間自動失効トークンと接続 URL を発行する。同時に窓口が開き、最後のトークンの期限が切れると自動で閉じる:
   ```sh
   remote-agent-token
   ```
2. 外部環境（Gemini VM）から `REMOTE_AGENT_URL` と `REMOTE_AGENT_TOKEN` を渡して実行する:
   ```sh
   REMOTE_AGENT_URL="https://nixos-desktop.<tailnet>.ts.net" \
   REMOTE_AGENT_TOKEN="<exp>.<sig>" \
   ~/gemini-dev/remote-dispatch.sh exec --cwd flake_public git status -sb
   ```

### コマンド一覧

サポートするサブコマンドは 4 つだけです。

```sh
# 任意のコマンド実行（--cwd には ~/sagyo 配下のリポジトリ名または任意のディレクトリを指定可能）
~/gemini-dev/remote-dispatch.sh exec --cwd flake_public git status -sb
~/gemini-dev/remote-dispatch.sh sh --cwd ~/sagyo/flake_public --timeout 300 "rg -n remote-agent-dispatch docs/"

# 長時間ジョブ（t3 / hermes / nix build 等）の非同期実行（--detach で PID とログパスを返す）
~/gemini-dev/remote-dispatch.sh sh --cwd flake_public --detach "hermes --profile coder chat --model anthropic/claude-sonnet-4 -q '差分を確認して'"

# 任意のパスに対する読み書き（相対パスは ~/sagyo 基準、~ 展開・行範囲指定・アトミック書き込み対応）
~/gemini-dev/remote-dispatch.sh read-file flake_public/README.md 1 40
~/gemini-dev/remote-dispatch.sh write-file ~/sagyo/flake_public/tmp-note.md "hello"
```

- `exec` / `sh` はホストの `pomu` 環境でそのまま実行され、`exit_code`・`output`（標準出力＋標準エラー）・`truncated`（256 KiB 超過時に `true`）を返します。タイムアウトは既定 120 秒（`--timeout` で 1〜600 秒）です。
- `--detach` を付けるとプロセスをバックグラウンド起動し、`job_id`・`pid`・`log_path`・`exit_code_path` を即座に返します。進捗やログは `read-file <log_path>` や `exec` で確認できます。
- `read-file` は行範囲（1 始まり両端含む）を指定でき、大きいファイルも 256 KiB 上限の範囲で先頭から順に返します。`write-file` は 512 KiB までアトミックに書き込みます。どちらも `hmac.key` へのアクセスは拒否します。

### 課金枠の使用率を確認する（`agent-quota`）

`agent-quota` は独立コマンドとして導入されるため、手元でもリモートから `exec agent-quota` でも実行できます。
出力 JSON の `quotas` には `claude`、`codex`、`agy` の 3 本があり、それぞれの `5h` と `weekly` に使用済みの割合 `used_pct`（0〜100）とリセット時刻 `reset_at`（ISO 8601、UTC）が入ります。取得できないフィールドは `null` になり、取得元の `source` と理由の `note` を参照できます。

| 課金枠 | 取得元 |
|---|---|
| `claude`（Opus 利用時） | Claude Code の `/usage` が使うアカウント共通の 5 時間・週間キャッシュ。Opus 専用の週間枠ではありません。30 分を過ぎたキャッシュや、すでにリセット時刻を過ぎた枠は使いません。必要なら Claude Code で `/usage` を開いて更新します。 |
| `codex`（sol 利用時） | `codex app-server` の `account/rateLimits/read` が返す Codex のアカウント枠。 |
| `agy`（Antigravity CLI） | 組み込みの `/usage` の JSON に含まれる Gemini の枠。Antigravity 内の Claude/GPT 用の枠は混ぜません。 |

## 設計

- **VM 内 Tailscale ではなく Tailscale Funnel（HTTPS/443）を使う**: Web 版 Gemini のサンドボックス VM は UDP 遮断と透過プロキシにより `tailscale up`（`ts2021` 制御プロトコル）が通らないため、通常の HTTPS POST で確実に到達できる Funnel 経由にする。
- **防衛線を入口の 1 時間自動失効 HMAC 認証に集約する**: 署名鍵（`~/.local/state/remote-agent-dispatch/hmac.key`、`600`）は `nixos-desktop` 内に閉じ、外部には期限付き署名トークンだけを渡す。ディスパッチャー本体は汎用コマンド 4 種（`exec` / `sh` / `read-file` / `write-file`）だけに絞り、エージェント固有のオプション追従やホワイトリスト管理を持たない。
- **トークンが有効な間だけ窓口を開け、鍵を使い捨てる**: トークンを持つ側は `pomu` として任意のコマンドを実行できるので、署名鍵も読める。常駐させて同じ鍵を使い続けると、1 回漏れた 1 時間のトークンから、いつまでも有効なトークンを作れてしまう。窓口は `remote-agent-token` が開け、最後の期限で閉じて鍵を消す。期限内にもう一度発行すると、同じ鍵のまま期限が延びる。`--detach` のジョブは閉じた後も続く。
  - 防げないこと: 期限内のトークンを持つ側は、`authorized_keys` への追記など、別の入口を作れる。信頼できる相手にだけ渡す。
- **事故防止の最小ガードと監査ログ**: タイムアウト・256 KiB 出力上限による安全な打ち切り、`read-file`/`write-file` での `hmac.key` 保護、および `~/.local/state/remote-agent-dispatch/audit.jsonl` への実行履歴記録（ファイル本文は記録しない）を行う。
- **課金枠の取得を `agent-quota` に分離する**: 3 本を並列に取得し、Codex は 3 秒、Antigravity は 8 秒で打ち切ります。取得に失敗した枠があっても終了コード 0 で結果を返し、CLI の生出力や例外本文は出力しません。
