# 外部作業環境からの限定エージェント呼び出し（remote-agent-dispatch / ts-oneshot-key）

Web 版 Gemini（Tasks VM）などの外部環境から、Tailscale の使い捨て接続と OpenSSH の `ForceCommand` 限定窓口を経由して、`nixos-desktop` の `t3`（pstack）および `hermes` を `pomu` の記憶・スキル・T3 画面を共有したまま呼び出すための構成です。

実装: [ts_oneshot_key.star](../../config/elements/ts_oneshot_key.star) · [ts-oneshot-key.py](../../modules/home-manager/dev/ts-oneshot-key.py) · [remote_agent_dispatch.star](../../config/elements/remote_agent_dispatch.star) · [remote-agent-dispatch.py](../../modules/home-manager/dev/remote-agent-dispatch.py)

## 前提・初回セットアップ（1 回だけ）

1. **Tailscale ACL に `tag:gemini-vm` を定義する**
   Tailscale Admin Console の Access Controls で、`tag:gemini-vm` から `nixos-desktop` の TCP 22 番だけを許可します（他端末や `tailnet_gate` の Web UI ポートは遮断）。
   ```json
   {
     "tagOwners": {
       "tag:gemini-vm": ["autogroup:admin"]
     },
     "acls": [
       { "action": "accept", "src": ["tag:gemini-vm"], "dst": ["nixos-desktop:22"] }
     ]
   }
   ```
2. **Tailscale OAuth Client を作成する**
   - Admin Console の **Settings → OAuth clients → Generate OAuth client** で、`Devices → Auth Keys (Write)` 権限のみを付け、タグを **`tag:gemini-vm`** に限定して作成する。
   - Client Secret を `secrets/secrets.yaml` の `ts_oneshot_client_secret` に `sops` で登録し、[config/owner.toml](../../config/owner.toml) に `ts_oneshot_client_id` を追記する。
3. **専用 SSH 公開鍵を登録する**
   - 外部環境（Gemini VM 等）で生成した専用の SSH 公開鍵を [config/owner.toml](../../config/owner.toml) の `remote_agent_public_key` に追記する。
4. **対象ホストのユーザーで有効化する**
   - `nixos-desktop` の `pomu` の `purposes` に `"ts_oneshot_key"` と `"remote_agent_dispatch"` を追加して rebuild する。
   - 秘密を持たせない `nixos-work-wsl` や、重い評価・ビルドを行わない `nixos-spin713` には追加しない。

## 使い方

1. 手元で使い切り・Ephemeral の Tailscale Auth Key を発行する:
   ```sh
   ts-oneshot-key
   ```
2. 外部環境（VM）で一時参加し、窓口経由で `t3`（pstack）や `hermes` を呼び出す:
   ```sh
   TS_AUTHKEY="tskey-auth-..." ~/gemini-dev/ts-connect.sh
   ~/gemini-dev/remote-dispatch.sh status
   ~/gemini-dev/remote-dispatch.sh t3-run flake_public "タスク内容"
   ~/gemini-dev/remote-dispatch.sh job-status <job_id>
   ~/gemini-dev/remote-dispatch.sh job-log <job_id>
   ~/gemini-dev/ts-disconnect.sh
   ```

## 設計

- **Tailscale SSH ではなく OpenSSH の `restrict,command="..."` を使う**: Tailscale SSH は `authorized_keys` の `command="..."` を通らないためフルシェルになる。既存 `sshd` にコマンド強制付き専用鍵を置くことで、`pomu` の記憶・T3 画面を共有しつつ許可サブコマンド以外を拒否する。
- **非同期ジョブ実行にする**: `t3-pstack-run.sh --wait` は数分以上かかり外部環境のコマンドタイムアウトに当たるため、窓口側でバックグラウンド起動して `job_id` を即返し、`job-status` / `job-log` で進捗や GUI 質問待ち（終了コード 2）を確認する。
- **普段は経路を閉じる**: VM 側は `--state=mem:` で一時参加し、作業終了時に `ts-disconnect.sh` で切断することでノードが自動消滅し、常時接続のリスクを残さない。
