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

## 設計

- **VM 内 Tailscale ではなく Tailscale Funnel（HTTPS/443）を使う**: Web 版 Gemini のサンドボックス VM は UDP 遮断と透過プロキシにより `tailscale up`（`ts2021` 制御プロトコル）が通らないため、通常の HTTPS POST で確実に到達できる Funnel 経由にする。
- **1 時間自動失効のローカル HMAC 鍵で認証する**: 署名鍵（`~/.local/state/remote-agent-dispatch/hmac.key`、`600`）は `nixos-desktop` 内に閉じ、外部環境へは期限付き署名トークンだけを渡す。
- **許可コマンドと非同期ジョブに絞る**: `status` / `t3-run` / `hermes-run` / `job-status` / `job-log` / `t3-show` 以外は拒否し、重い実行はバックグラウンド化して `job_id` でポーリングする。
