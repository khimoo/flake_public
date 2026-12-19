# Google Cloud（GCE）へのビルド・xsaved のオフロードとローカル復帰

> **撤去済み（2026-12）**: `nixos-gce` と `flake-cache-worker`、キャッシュのバケット、サービスアカウント、WIF、GitHub の変数 `FLAKE_CACHE_*` は削除した。ホストの表 `hosts/nixos-gce/default.nix` も消した。要素（`machine_nixos_gce`、`deploy_from_cache` など）とこの文書は、記録として残している。xsaved は nixos-desktop と nixos-oci に移した（[設計](../architecture/xsaved-oci.md)）。

Google Cloud のウェルカムクレジット（無料トライアル）期間中、Google Compute Engine（GCE）上の NixOS VM（`nixos-gce`）に Nix リモートビルド、Rust の `cargo remote-run`、および `xsaved`（常駐検索サーバー）を移して動かし、期間終了前に `nixos-desktop` へ戻す手順です。

設計ドキュメント: [GCE オフロードの設計](../architecture/gce-offload.md)

## 1. 初回構築（`nixos-anywhere` による GCE VM の NixOS 化）

1. **GCE インスタンスの作成**:
   Google Cloud コンソールまたは `gcloud` で、Debian または Ubuntu の標準 VM（例: `e2-standard-8` Spot または `e2-standard-4`、UEFI / Shielded VM 既定、ブートディスク 200 GB 以上、`tailscale` タグ付き）を作成します。作成時のメタデータ `ssh-keys` に、`hosts/owner.nix` の `lan_public_key`（`~/.ssh/id_lan.pub`）を `pomu:` プレフィックス付きで登録します。
2. **`nixos-anywhere` の実行**:
   `nixos-desktop` のチェックアウトから以下を実行し、ビルド済みの `nixos-gce` 構成を書き込んで再起動させます（ブート用の永続ディスク `/dev/disk/by-id/google-persistent-disk-0` が [hardware.nix](../../hosts/nixos-gce/hardware.nix) の `diskoScript` で自動初期化されます）。
   ```sh
   nix run nixpkgs#nixos-anywhere -- -i ~/.ssh/id_lan --flake .#nixos-gce --target-host pomu@<GCEの外部IP>
   ```
3. **Tailscale への参加**:
   再起動後に `ssh -i ~/.ssh/id_lan pomu@<GCEの外部IP>` でログインし、tailnet に参加させます（[tailscale.md](./tailscale.md) 参照。`nixos-gce` の `wheel` グループはパスワードなしで `sudo` を実行できます）。
   ```sh
   sudo tailscale up
   ```
   参加後、手元のマシンから `ssh gce-ts` で接続できることを確認し、Google Cloud 側のファイアウォールでは外部からの直接の TCP 22 番を閉じて Tailscale（UDP 41641）経由の接続に絞ります。
4. **チェックアウトの配置**:
   GCE 上で `/etc/nixos` のリンク先となる `~/sagyo/flake_public` を clone します。
   ```sh
   mkdir -p ~/sagyo && git clone https://github.com/khimoo/flake_public.git ~/sagyo/flake_public
   ```

## 2. 役割の切り替え（`nixos-desktop` → `nixos-gce`）

サービス（`serve_*`）の担当ホストは、[find_home_server.nix](../../props/network/find_home_server.nix) が `expose_services` を持つアカウントの `purposes` からサービスごとに解決します。同じ `serve_*` を 2 台同時に有効にすると評価が止まるため、移すサービスは `nixos-desktop` から外して `nixos-gce` に追加します。

### ステップ A: Nix / Rust ビルドを GCE に移す場合

1. [hosts/nixos-desktop/default.nix](../../hosts/nixos-desktop/default.nix) の `pomu` の `purposes` から、GCE へ移すサービス（`serve_builds`、`serve_kvm_builds`、`serve_workspace`）を外し、デスクトップ自身も GCE にビルドを投げるなら `"remote_build"` や `"cargo_remote_run"` を追加します。
   ```nix
   # hosts/nixos-desktop/default.nix の purposes（抜粋）
   "expose_services"
   "serve_quaderno_archive"
   "serve_alook"
   "serve_remote_desktop"
   "stay_awake"
   "remote_build"
   "cargo_remote_run"
   ```
   `serve_remote_desktop` は、GUI アプリを waypipe で手元に表示するときのサーバ役です。使い方は [Tailscale](tailscale.md#外出先からデスクトップの-gui-アプリを使うwaypipe) を参照してください。

   ※ `serve_workspace` を GCE に移した場合、`program_on_home_server` を選ぶホスト（`nixos-spin713`）の `agent_offload_notes` の接続先も `gce-ts` に変わります。
2. hosts/nixos-gce/default.nix（削除済み） の `pomu` の `purposes` に `"serve_builds"` と `"serve_workspace"` を追加します（Nested Virtualization を有効にした N2D 等の場合は `"serve_kvm_builds"` と、ハードウェアプロファイルへの `"local_kvm"` も追加できます）。
   ```nix
   # hosts/nixos-gce/default.nix（抜粋）
   purposes = [
     "expose_services"
     "serve_builds"
     "serve_workspace"
     "etc_nixos_link"
   ];
   ```
3. 各ホストへ適用します（`nixos-gce` は `@wheel` を `trusted-users` に入れているため、初回から `--target-host` で切り替えられます）。
   ```sh
   bash scripts/check.sh
   nixos-rebuild switch --flake .#nixos-gce --target-host gce-ts --sudo
   sudo nixos-rebuild switch --flake .#nixos-desktop
   ```

### xsaved

xsaved は `nixos-oci` へ移します。`nixos-gce` から切り替える手順と GCE の撤去は [xsaved-oci.md の移行手順](../architecture/xsaved-oci.md#移行手順) にあります。

## 3. クレジット終了前のローカル（`nixos-desktop`）への復帰手順

無料トライアルのまま運用する場合、クレジット残高が尽きるか 90 日が経過した時点でインスタンスが停止します。**必ず残高と期間が残っているうちに**以下の順序で `nixos-desktop` へ戻します。

1. **`purposes` を `nixos-desktop` に戻して switch**:
   - `hosts/nixos-gce/default.nix` の `purposes` から `serve_*` を外す。
   - `hosts/nixos-desktop/default.nix` の `pomu` の `purposes` に `"serve_builds"`、`"serve_kvm_builds"`、`"serve_workspace"` を戻し、`"remote_build"` や `"cargo_remote_run"` を外す。
   - `nixos-desktop`、`nixos-spin713` の順に switch する。
2. **xsaved**: [xsaved-oci.md の移行手順](../architecture/xsaved-oci.md#移行手順) で `nixos-oci` へ移す。
3. **GCE リソースの削除**:
   Google Cloud コンソールで VM インスタンスと永続ディスクを削除します。

## 4. NixOS 構成の自動更新（`auto_upgrade`）

hosts/nixos-gce/default.nix（削除済み） で `auto_upgrade`（[auto_upgrade.nixos.nix](../../props/system/auto_upgrade.nixos.nix)）を有効にすると、NixOS の `system.autoUpgrade` により毎日 03:00（JST、最大 15 分のランダム遅延あり）に `github:khimoo/flake_public#nixos-gce` から自動で `nixos-rebuild switch` を実行します。カーネル更新があっても自動再起動はしません（`allowReboot = false`）。

- **初回反映**: `auto_upgrade` を有効にする最初の 1 回は手元から適用します。
  ```sh
  nixos-rebuild switch --flake .#nixos-gce --target-host gce-ts --sudo
  ```
- **稼働・ログ確認**: ヘッドレスのため失敗通知は画面に出ません。必要に応じて `gce-ts` 上で確認します。
  ```sh
  ssh gce-ts 'systemctl list-timers nixos-upgrade.timer'
  ssh gce-ts 'journalctl -u nixos-upgrade -n 50 --no-pager'
  ```
- **即時実行テスト**: 次回のタイマーを待たずに 1 回実行したい場合は以下を実行します。
  ```sh
  ssh gce-ts 'sudo systemctl start nixos-upgrade.service'
  ```
- **対象外のもの**: xsaved のソース更新には [xsaved の更新手順](xsaved.md#xsaved-を更新する)を使います。また、GCE 上のローカル checkout（`~/sagyo/flake_public`）は自動では `git pull` されないため、手元で使う際は必要に応じて `git pull` または `pull-repos` を実行してください。
