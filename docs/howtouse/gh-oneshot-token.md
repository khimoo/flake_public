# 短命 GitHub トークン発行（gh-oneshot-token）

外部の作業環境（Web 版 Gemini の Tasks VM や一時コンテナなど）へ一時的に GitHub 権限を渡すため、手元のマシンから **1 時間で自動失効する GitHub App Installation Access Token** を発行するコマンド（`gh-oneshot-token`）です。

実装: [gh_oneshot_token.home.nix](../../props/agents/gh_oneshot_token.home.nix) · [gh-oneshot-token.py](../../props/agents/gh-oneshot-token.py)

## 前提・初回セットアップ（1 回だけ）

1. **自分専用の GitHub App を作成する**
   - GitHub の **Settings → Developer settings → GitHub Apps → New GitHub App** を開く。
   - Webhook は無効にし、インストール先は **Only on this account** にする。
   - **Repository permissions** は最小限にする:
     - `Contents`: Read and write
     - `Pull requests`: Read and write
     - `Actions`: Read-only（CI ログを読む場合）
     - **`Workflows`: No access**（外部エージェントによる `.github/workflows/` の変更を禁止するため）
   - 作成後に Private key（`.pem`）を発行し、App を対象リポジトリへインストールする。
2. **`secrets/secrets.yaml` と `hosts/owner.nix` へ登録する**
   - 発行した `.pem` を `secrets/secrets.yaml` の `gh_oneshot_app_key` に `sops` で暗号化して登録する。
   - [hosts/owner.nix](../../hosts/owner.nix) に `gh_oneshot_app_id` と `gh_oneshot_installation_id` を追記する。
3. **対象ホストのユーザーで有効化する**
   - 秘密を持たせる個人ホスト（`nixos-desktop` など）の選択に `gh_oneshot_token(<ホスト>, <ユーザー>)` を追加し、rebuild する。
   - 秘密を持たせない `nixos-work-wsl` には追加しない。

## 使い方

リポジトリ名の指定は必須です（`owner/repo` 形式でも可）。

```sh
# 対象リポジトリ限定の PR 作成用トークン（1 時間で失効）
gh-oneshot-token flake_public

# 読取専用（contents:read のみ）で発行
gh-oneshot-token --ro agents-private

# トークン文字列のみ出力（クリップボードへコピーする例）
gh-oneshot-token --raw flake_public | wl-copy
```

## 設計

- **手元マシンに鍵を閉じ、外部環境へは短命トークンだけを渡す**: 共有 VM や一時環境に `.pem` 秘密鍵を置くと無期限にトークンを再発行できてしまうため、発行処理は `flake_public` 管理下の手元ホストに置く。
- **リポジトリ指定を必須にする**: GitHub API は `repositories` を省略するとインストール先全リポジトリへアクセス可能なトークンを返すため、CLI 側で明示指定を必須にして過大な権限の誤発行を防ぐ。
- **`Workflows` 権限を付けない**: 外部エージェントが勝手に CI ワークフローを追加・改変する事故を GitHub の権限境界で物理的に防ぐ。
- **`use_ai_agents` に含めない**: 会社 PC（`nixos-work-wsl`）へ秘密鍵を持ち込まないため、`use_ai_agents` とは独立したコンポーネントとして必要なホストの [hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で個別に選ぶ。
