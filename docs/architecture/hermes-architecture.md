# Hermes Agent 統合アーキテクチャ設計書 v3（`flake_public` 向け改訂版）

* **作成日**: 2026-12-24（敵対的レビュー第2回＋`aiboard` OCI 集約方針反映版）

* **ステータス**: Phase 0 を済ませ、Phase 1a の試験環境を `nixos-oci` に適用した（2026-12-24）。Stage 1（`default` の移行）は 2026-12-25 に行った（[11.3](#113-stage-1default-の移行)）。Stage 2（`aiboard` の移行）も同日に行った（[11.5](#115-stage-2aiboard-の移行)）。Phase 2 と Phase 3 も同日に実装した（[12 章](#12-phase-2-と-phase-3-の実装2026-12-25)）。結果は [10 章](#10-phase-0-の実測と確認の結果2026-12-24) と [11 章](#11-phase-1a-の実装と適用手順)

* **対象ホスト**: `nixos-oci`（`aarch64-linux` / ARM A1・12 GB RAM 前提）、`nixos-desktop`、`nixos-spin713`（全3台 NixOS / `flake_public` 管理）＋ スマートフォン

* **参照基準**: `flake_public`（`1a5a843`）および `flake.lock` 固定版 Hermes Agent v1.0.6（`c080d349`）

## 1. 目的・前提・v2 からの主要改訂点

### ユーザーの決定事項

1. **単一母艦（個人対話・`aiboard`・自律ループ）**: `nixos-desktop`・`nixos-spin713`・スマホから同一の `SOUL.md`・記憶・履歴を使うため、Hermes の母艦を最終的に **`nixos-oci` 1台へ集約** する（`default` を先行移行し、安定後に `aiboard` も `nixos-oci` へ寄せる）。

2. **マルチノード操作（手足）**: 母艦から `nixos-desktop` と `nixos-spin713` の両方へ、シェル・ファイル・実ブラウザ・`computer_use` を限定的に委譲できる構成を目指す。

3. **自律ループの段階的権限緩和**: 最小権限（読み取り・通知のみ）で運用を開始し、実績に基づいて段階的に権限を緩める。

4. **プロバイダ構成**: `local-router` / `vertexcloud` / `gemini`（API Key）/ `openai-codex` / `claude-cli` の 5系統。新規課金サービス（Nous Cloud 等）は追加しない。

5. **マルチモーダル・Web**: 音声（`voice`/`tts`/`stt`）・画像動画生成（`image_gen`/`video_gen`）はオフ。Web 検索は Codex 枠（`openai-native`）から切り離し、`web_extract` は LLM 要約なしの原文取得を維持する。

### 第2回敵対的レビューを受けた主な設計修正

* **`aiboard` も段階的に `nixos-oci` へ集約**: `default` と `aiboard-*`（7プロファイル）を最終的に `nixos-oci` 1台（`multiplex_profiles: true`）へ寄せることで、Codex / Claude OAuth の 2台複製によるトークン失効・競合問題を根本解消する。移行中の過渡期のみプロバイダ別所有権を守る。

* **自律ジョブの OS レベル隔離（P0）**: 同一 Gateway・同一 OS ユーザー・同一 `HERMES_HOME` では環境変数を絞ってもディスク上の認証ファイルへ到達できる。自律監視は **別 OS ユーザー（またはコンテナ）で実行する最小権限ワーカー** とし、監視結果のみを安全な経路で単一の個人母艦へ送る（履歴・記憶の単一性を維持しつつ OS レベルで隔離）。

* **真の fail-closed 判定（P0）**: 固定版 `pre-gate` はラッパーの OOM / SIGKILL / 起動失敗時に agent が起動する余地が残る。判定は **`systemd timer`（または `no_agent` スクリプトジョブ）側で `gemini-decide` を実行し、明示的に成功かつ起動要と返った場合のみ agent を起動する** 方式へ変更。

* **スマホ接続の認証・TLS 仕様（P0）**: 公式 Mobile は自ホスト Gateway（`:9120`）の HTTPS 接続に対応（Nous Cloud 課金不要）。**`loopback` バインド＋Tailscale Serve（HTTPS 終端）＋Webapp 認証を有効化**し、**Tailscale Funnel による外部公開は禁止**する。

* **細部の改善 4点**: `/etc/hermes/config.yaml` の managed scope 比較、Hermes 側 global `fallback_providers` のデフォルト空化（自動切替は専用 router のみに限定）、`HERMES_HOME` 全量棚卸しと双方向切り戻し手順、Phase 0 の依存最小化（router 切り出しを後回しにし、まず OCI 試験環境で最小疎通を確認）。

## 2. 全体トポロジ・接続セキュリティ・「単一母艦」の境界

| 役割 | 対象ホスト | 担う責務 | 単一化・セキュリティ境界 |
| ----- | ----- | ----- | ----- |
| **脳（単一母艦）** | `nixos-oci`（`aarch64-linux`） | 常駐 Gateway（`default` の `SOUL.md`・`memories/`・`state.db`・Webapp・Mobile App、および段階移行後の `aiboard-*` 7プロファイル） | 最終的に Hermes の稼働場所を 1台へ集約し、OAuth 2台重複を解消する。常駐定義は固定版付属の Nix モジュールと比較して決定。 |
| **自律監視ワーカー** | `nixos-oci`（**別 OS ユーザーまたはコンテナ**） | `systemd timer`＋`gemini-decide` による監視・収集・通知 | 個人母艦の `HERMES_HOME` や認証ファイルへアクセス不可。結果のみ安全な経路で母艦へ送信。 |
| **クライアント** | `nixos-desktop`、`nixos-spin713`、スマホ | Tailscale 経由で母艦へ接続 | スマホ（公式 Mobile / Webapp）は **loopback＋Tailscale Serve（HTTPS）＋Webapp 認証**（Funnel 禁止）。 |
| **手足（限定ワーカー）** | `nixos-desktop`、`nixos-spin713` | 母艦からの明示指示のみを受け、対象端末の限定操作・実ブラウザ・`computer_use` を実行 | 汎用 LAN 鍵（`ssh_route`）は OCI に置かない。`nixos-desktop` には Hermes 専用の鍵で `pomu` として入る（[11.4](#114-手足nixos-desktop-と-nixos-spin713-の操作)）。 |
| **GPU 推論提供** | `nixos-desktop` | 起動中のみ PolyStrata Qwen4（`:8080`）を Tailscale 内限定公開 | `aiboard` 移行完了後、`nixos-desktop` は Hermes 本体を持たずクライアント＋手足＋GPU 推論ノードに専念。 |

### スマホ・Webapp 接続のセキュリティ設計（P0）

* **Nous Cloud 不要**: 公式 Mobile アプリは自ホスト Gateway（`:9120`）への HTTPS 接続に対応するため、新規課金なしでスマホ利用を満たせる。

* **認証省略の禁止**: Webapp にログインできる利用者は Gateway の OS ユーザー権限で任意コマンドを実行できる。Tailscale 内であっても Webapp 認証を省略せず、以下の 3点セットを必須とする：

  1. Gateway は `127.0.0.1:9120`（loopback）のみにバインドする。

  2. Tailscale 内向けの HTTPS 終端は **Tailscale Serve** を使用する。

  3. **Tailscale Funnel（インターネット公開）は絶対に使用しない**。Webapp 側の認証（Basic Auth 等）を必ず有効にする。

## 3. 設定・状態・スキルの 3層管理（managed scope 比較含む）

| 層 | 管理方式 | 対象 | 設計の意図 |
| ----- | ----- | ----- | ----- |
| **Layer 1: 完全宣言的** | Nix（`/nix/store`）＋ SOPS-Nix | 常駐サービス、`gemini-decide`、ワーカー認証、SOPS 経由の固定 API キー | 再現性とホスト間移行の容易さを担保する。 |
| **Layer 2: 宣言的ポリシー固定** | **(A) 固定版の managed scope（`/etc/hermes/config.yaml`）を採用**（[10.3](#103-managed-scope-と付属-nix-モジュール)）。(B) `home.activation` YAML マージは採らない | 固定したい設定骨格（`providers`、`web`、`platform_toolsets` 等）。`skills.external_dirs` だけは managed scope から読まれないので、利用者の `config.yaml` に `agent-sync` で足す | 毎回 YAML マージを自前実装する前に、固定版 Hermes の `/etc/hermes/config.yaml` で指定項目のみ固定できる仕組みと、付属 Nix モジュールの managed install が CLI/GUI からのモデル変更を止めないかを事前検証する。**注意**: managed scope の `.env` は全ユーザーから読める可能性があるため、秘密情報は絶対に置かず SOPS 経由のユーザー限定パスへ置く。 |
| **Layer 3: 動的データ＋整合バックアップ** | ランタイム書き込み＋整合バックアップ | `auth.json`、`state.db`（WAL 込み）、`sessions/`、`mcp-tokens/`、`memories/`、`SOUL.md`、`cron/`、自己改善スキル | 実行時に更新される状態は Nix で上書きしない。 |

### スキルの現状と競合ルール

* `~/.hermes/skills` は Hermes が書き込む実体のディレクトリで、`agents-private/hermes-skills` は利用者の `config.yaml` の `skills.external_dirs` から読む（[理由](../howtouse/cli-tools/hermes-agent.md#hermes-が書くスキルを設定リポジトリと分ける)）。

* `skills.external_dirs` を用いる場合、同名スキルではローカル（自動生成）スキルが優先される。宣言スキルの意図せぬ上書きを防ぐため、自己改善スキルの命名規則（`learned-*` 等）または `agents-private` での Git 差分レビュー運用のどちらかを選定する。

## 4. プロバイダ・OAuth 所有権・fallback 設計

### 4.1 接続する 5系統のプロバイダと fallback 方針

* 系統: `local-router` / `vertexcloud` / `gemini`（API Key）/ `openai-codex` / `claude-cli`

* **Hermes 側の global `fallback_providers` はデフォルトで空にする**:

  * 理由: モデル固定時に設定を書き換える方式は同時セッション間で競合し、固定プロファイルを分けると履歴・記憶の単一化と衝突する。

  * したがって、**Hermes 自体は常に「ユーザーが明示したモデル」のみを呼び出し、自動フォールバックが必要な箇所だけを専用の `local-router` 側で吸収する**。

* **`auxiliary` スロット**: `vision` は `auto`（対応モデルはネイティブ読込）。`compression` / `title_generation` / `curator` は軽量外部枠（`gemini-3.5-flash-lite` 等）へ分離するか、完全ローカル優先にするかを明示選択する。

### 4.2 プロバイダ別 OAuth / 認証所有権（最終集約と移行過渡期）

`openai-codex` は固定版の公式仕様上、同一アカウントの複数ログインが同一トークン系列に属し旧ログインを失効させ得る。

* **最終状態（`aiboard` も `nixos-oci` へ移行後）**: 全 Hermes プロファイル（`default`＋`aiboard-*`）が `nixos-oci` 1台に集約されるため、OAuth 2台複製問題は構造的に解消する。

* **過渡期（`default` 先行移行〜`aiboard` 移行完了まで）**: 以下の所有権ルールで 2台重複を防ぐ。

| プロバイダ | 認証方式 | 過渡期の所有ホスト（[10.6](#106-過渡期の-oauth-所有権の決定) で確定） | 最終状態の所有ホスト |
| ----- | ----- | ----- | ----- |
| **`openai-codex`** | OAuth（`device_code`） | **`nixos-desktop`**（`aiboard` が Stage 2 まで使い続けるため） | `nixos-oci` のみ |
| **`claude-cli`** | Claude Code のログイン | **`nixos-desktop`**（ヘッドレス更新は未検証） | `nixos-oci` のみ |
| **`vertexcloud`** | `gcloud` / SA 鍵 | OCI は SA 鍵（SOPS）、desktop は個人 `gcloud`（競合なし） | `nixos-oci`（SA 鍵） |
| **`gemini`（API Key）** | API Key | 独立利用可（レート制限のみ共有に注意） | `nixos-oci`（SOPS） |

## 5. 24時間自律ループ：OS 隔離と `systemd timer` fail-closed（P0）

### 5.1 権限分離と段階的緩和（履歴の単一性は維持）

同一 Gateway・同一 OS ユーザー・同一 `HERMES_HOME` のままでは、`cron` からディスク上の認証ファイルや設定へアクセスできるリスクが消えない。

* **Step 1（初期運用・OS レベル最小権限）**:

  * 自律監視は **個人母艦とは別の OS ユーザー（またはコンテナ）** で実行する。

  * 実行環境には、個人母艦の `HERMES_HOME`・書き込み可能な Git 鍵・外部投稿トークン・手足ノード認証を一切配置しない。

  * ツールも `cron` 側のシェル・ファイル書き込み・MCP・ブラウザを必要最小限（原則読み取り・検索のみ）に絞る。

  * 監視・調査の結果だけを安全な限定経路（例: 通知、または個人母艦への追記専用インボックス）で母艦へ渡すことで、**個人母艦の履歴・記憶は単一のまま維持**する。

* **Step 2（運用実績後）**: 壊れても即ロールバックできる隔離領域への書き込みのみ個別許可。

* **Step 3（安定後）**: 必要性が実証された操作のみ許可リストへ追加。

### 5.2 真の fail-closed 判定（`systemd timer` 駆動）

* 固定版 Hermes の `cron` pre-gate は、スクリプトの OOM / SIGKILL / 起動失敗時に `wakeAgent: false` を返せずエージェント起動へ進む余地がある。

* したがって pre-gate ラッパーは採用せず、**`systemd timer`（または `no_agent` スクリプトジョブ）側で `gemini-decide` を呼び出し、プロセスが正常終了かつ明示的に「起動要」と返したときだけエージェント（対象モデル指定）を起動する**。

* これにより、OOM・ネットワーク障害・タイムアウト・クラッシュのいずれも確実に **起動しない（fail-closed）** ことが OS レベルで保証され、同時に `gemini-decide`（`choice`）の結果に応じたモデル別ジョブ起動も自然に実現できる。

## 6. `llm-fallback-router` と Colab の位置づけ

* **Colab は永続基盤から切り離す**: Colab 公式 FAQ 上、managed runtime 全般で非対話 Web サービス・リモートプロキシ接続が制限されている（Google AI Pro でも不変）。24時間自律ループは Colab に依存させず、規約適合性を確認できた範囲で **人間が任意に使う補助枠** に留める。

* **3モデルと切り出し**: `glimmer-or-qwen4`（自動）/ `colab-glimmer`（固定）/ `local-qwen4`（ローカル固定・CU 消費ゼロ）は、OCI 試験運用の確立後に `t3code.home.nix` から独立 prop へ切り出して導入する。自動化を行う場合はクラウド側の割り当て ID を記録し、`colab sessions` / `colab stop` で実停止を照合する。

## 7. Web 検索・本文抽出とマルチモーダル

* 音声（`voice` / `tts` / `stt`）および画像・動画生成（`image_gen` / `video_gen`）はオフ。

* `web.backend: openai-native` を廃止し、Codex 枠から独立させる。

* 検索と本文抽出は鍵なしの Tavily（`web.backend: tavily`、`web.provider_tier.tavily: free`）にする。Nix 版には `ddgs` が入っておらず、`ddgs` は検索専用で `web_extract` を受け持てないため（[10.5](#105-web-検索と本文抽出)）。

* `web.keyless_fallback: true`（上流の既定）にし、Tavily が失敗した呼び出しだけを他社（exa / parallel / firecrawl / keenable）の鍵なしの輪へ 1 回再送させる。鍵なし Tavily は IP ごとの制限で 429 を返すことがある（[10.5](#105-web-検索と本文抽出)）。`web_extract` は必ず外部サービスへ対象 URL を送信するため、社内・個人限定 URL を送らない境界を運用ルールとする。

## 8. 移行・テスト期間・双方向切り戻し手順

移行前の単方向バックアップだけでは、OCI 切替後に増えた新しい履歴・`cron` 変更を切り戻し時に失う。

1. **`HERMES_HOME` の全量棚卸し**: 移行前に `nixos-desktop` の実機 `HERMES_HOME` を列挙し、移行対象（`state.db` + WAL、`sessions/`、`memories/`、`SOUL.md`、`cron/`、`mcp-tokens/`、`profiles/aiboard-*`、自己改善スキル等）と非移行対象（キャッシュ・一時ファイル・ロック）を確定する。

2. **OCI 新規試験環境での先行検証（データ移行前）**: 既存データを移す前に、OCI 上へ新規の最小試験環境を立て、1ターン完了・スマホ接続（Tailscale Serve＋認証）・再起動後のセッション再開を確認する。

3. **段階的本移行（`default` 先行 → 安定後に `aiboard` 移行）**:

   * **Stage 1（`default` 移行）**: `nixos-desktop` の個人用 `cron`・Gateway 停止を確認 → `state.db` を停止状態（または `sqlite3 .backup`）で WAL ごと整合バックアップ → OCI へ転送・起動（過渡期の OAuth 所有権ルールを適用）。

   * **Stage 2（`aiboard` 移行）**: Stage 1 が安定し、ARM A1（12 GB）のメモリ余裕を確認できた段階で、`service_host(aiboard) = nixos-oci` へ切り替え、`aiboard-*` 7プロファイルを OCI へ集約（これで OAuth 2台重複を完全解消）。

4. **テスト期間と双方向切り戻し**:

   * 各ステージ切替後にテスト期間を設け、OCI 側でも整合バックアップ（`sqlite3 .backup`＋`sessions/`・`memories/`・`cron/`・自己改善スキル）を継続取得する。

   * 切り戻し時は OCI の Gateway・`systemd timer` を停止し、**OCI 側で更新された最新バックアップ一式を `nixos-desktop` へ戻してから**旧環境を再開する。

## 9. 改訂版フェーズ計画（依存最小順）

### Phase 0（OCI 試験環境の最小疎通＋仕様・メモリ確認）

* \[x\] `nixos-oci`（`aarch64-linux`）の空き RAM・負荷計測（ビルドと Gateway の常駐を確認済み）（`xsaved`＋`default`＋`aiboard-*` 7プロファイル同居時のメモリ余裕を見積もる）、Hermes v1.0.6 の ARM ビルド・起動確認

* \[x\] 固定版付属 NixOS / Home Manager モジュール、および `/etc/hermes/config.yaml` managed scope と GUI モデル変更の両立性確認

* \[x\] OCI 上の **新規試験環境** で、1プロバイダ（Gemini の API Key。スマホのブラウザでのログインは人間が確かめる）による 1ターン完了・スマホ接続（loopback＋Tailscale Serve＋Webapp 認証）・再起動後のセッション再開を確認

* \[x\] `nixos-desktop` の `HERMES_HOME` 全量棚卸し、`~/.hermes/skills` の実権限確認、過渡期 OAuth 所有権の確定、Nix 版 `ddgs` 依存・`tavily` opt-in 確認

### Phase 1（OCI 本番母艦化：`default` 先行 → `aiboard` 集約）

* **1a（`default` 移行）**: 常駐 Gateway 定義、managed scope（または所有キー限定マージ）による骨格設定（global `fallback_providers` 空、`web` 脱 Codex、不要ツールオフ）、整合移行＋テスト期間＋双方向切り戻し体制の確立。

* **1b（`aiboard` 移行）**: `default` 安定＋メモリ余裕確認後に `service_host(aiboard) = nixos-oci` へ切り替え、全 Hermes プロファイルと OAuth 認証を OCI 1台へ完全集約。

### Phase 2（自律監視ループ Step 1：OS 隔離＋fail-closed）

実装: [12.2](#122-見張りhermes_watch)

* 別 OS ユーザー（またはコンテナ）＋ `systemd timer` ＋ `gemini-decide`（正常終了＋起動要のみ発火）で最小権限の監視・通知を開始。

### Phase 3（`llm-fallback-router` 切り出し＋限定ワーカーノード）

実装: [12.1](#121-3-つのモデル)、[11.4](#114-手足nixos-desktop-と-nixos-spin713-の操作)

* `llm-fallback-router` を `t3code.home.nix` から独立 prop 化して 3モデル対応（Colab は任意補助枠）。

* 専用ワーカー認証（非汎用 LAN 鍵）で `nixos-desktop` / `nixos-spin713` の手足を接続し、運用実績に応じて自律権限の Step 2 以降を検討。

## 10. Phase 0 の実測と確認の結果（2026-12-24）

上流の挙動は Hermes Agent v1.0.6（`c080d349`）のソースで確かめた。パスはそのリポジトリからの相対パスである。

### 10.1 `nixos-oci` の資源と Hermes の ARM ビルド

`ssh oci-ts` で 2026-12-24 06:14（JST）に測った値（実測）:

| 項目 | 値 |
| ----- | ----- |
| CPU / 負荷 | `aarch64`、2 vCPU。load average 0.00 / 0.06 / 0.09。稼働 19 日 |
| メモリ | 合計 11,912 MiB、available 8,988 MiB、swap なし。`/proc/pressure/memory` は avg300 = 0.00 |
| 主な常駐 | `xsaved serve`（RSS 2.1 GiB）、PostgreSQL（合計約 0.5 GiB）、Caddy、tailscaled |
| ディスク | `/` 196 GB のうち空き 124 GB |
| 前提 | `pomu` は linger 有効。443 と 9120 は未使用。`~/.hermes`・`/etc/hermes`・Tailscale Serve の設定はまだない |

`nixos-desktop` の現行 Gateway（`default` と `aiboard-*` 7 プロファイルを 1 プロセスで multiplex）は RSS 393 MiB だった（`x86_64`、起動後 9 時間、実測）。OCI でも同じ multiplex 構成なら Gateway 本体は 0.5 GiB 前後で、available 約 9 GiB に対して余裕は大きいと見積もる（推定。ツールが起こす子プロセスと Webapp の負荷は含まない）。Stage 2 の前に、OCI での実際の RSS を測り直す。

ARM ビルド: `nixos-oci` の `pkgs.hermes-agent`（`aarch64-linux`）は `nixos-oci` 上でビルドでき、`hermes --version` は `upstream c080d349` を返した（[10.7](#107-検証の記録)）。Gateway としての起動は switch 後に確かめる。

### 10.2 現行の `serve_hermes` と付属 Nix モジュールの比較

* 現行の `serve_hermes`（`props/agents/services.dsl`）は `hermes` パッケージと ssh の受け口（`expose_services`）だけを入れる。常駐の Gateway はなく、`nixos-desktop` の Gateway（`hermes --profile default gateway run --quiet`）は接続した Hermes Desktop が起動している。
* 付属の NixOS モジュール（`nix/nixosModules.nix`）は専用のシステムユーザー `hermes` と `/var/lib/hermes/.hermes` で Gateway を動かす。Home Manager モジュール（`nix/homeManagerModules.nix`）は利用者のユーザーサービスとして動かす。
* どちらのモジュールも単位に `HERMES_MANAGED` を置き、`$HERMES_HOME/.managed` を必ず書く（`nix/moduleCommon.nix` の `processEnvironment` と `mkStateScript`）。この印があると `save_config` が拒否し（`hermes_cli/config.py`）、Webapp のモデル変更は 409 を返す（`hermes_cli/web_routers/_common.py`）。`hermes model`・`hermes config set`・Webapp のモデル選択が止まり、会話中の `/model` だけが通る。
* **決定**: 付属モジュールは使わず、`pomu` のユーザーサービス `hermes-agent.service`（`hermes gateway run`）を自前で定義する。理由は、(1) CLI・GUI からのモデル変更を止めない、(2) `~/.hermes`・ssh 経由の Hermes Desktop 接続（`use_hermes`）・`profiles/aiboard-*` の配置を `nixos-desktop` と同じに保てる、の 2 点。
* 単位名を `hermes-gateway.service` にしない。Hermes は起動・再起動のたびに同名の単位を自分の雛形と比べて書き直す（`hermes_cli/gateway.py` の `refresh_systemd_unit_if_needed`）ため、Home Manager が張る store へのリンクと衝突する。終了コードの扱い（75 で再起動、78 で停止）は雛形（`hermes_cli/gateway_systemd_unit_text.py`）に合わせた。

### 10.3 managed scope と付属 Nix モジュール

* `/etc/hermes/config.yaml`（または `$HERMES_MANAGED_DIR`）は、利用者の `config.yaml` にキーごとに深くマージされ、managed の値が勝つ（`hermes_cli/managed_scope.py`）。リストは 1 つの値として丸ごと置き換わる。
* 固定したキーへの `hermes config set` は拒否され、`save_config` は固定キーを落として保存する。付属モジュールの `HERMES_MANAGED` とは別の仕組みで、固定していないキーの書き込みは止めない。
* `model.*` を固定すると、`hermes model` と Webapp では変更が落ち、会話中の `/model` は書けても次の読み込みで黙って戻る。したがって `nixos-oci` では `model.*` と `agent.reasoning_effort` を固定しない。使うモデルが 1 つだけの `nixos-work-wsl` では、初回の設定を無くすために、既定のモデルだけを固定する（[local_hermes.nixos.nix](../../props/agents/local_hermes.nixos.nix) の `defaultProvider`）。
* `/etc/hermes/.env` は最後に override で読まれる。文書は root 所有・0644（全員が読める）を指定し、コードは権限を調べない（`hermes_cli/env_loader.py`）。秘密は置かない。
* 実測（2026-12-24、`nixos-desktop` で同じ revision の `hermes` と一時ディレクトリを使用）: 実装した managed scope の下で、`web.backend` と `fallback_providers` への `hermes config set` は「managed by your administrator」で拒否された。`model.default` と `webapp.public_url` は利用者の `config.yaml` に保存され、`hermes config get` で読めた。

### 10.4 `nixos-desktop` の `HERMES_HOME` と skills

`~/.hermes` は合計 530 MiB（2026-12-24 実測）。主な大きさは `state.db` 226 MiB（＋WAL 0.8 MiB）、`profiles/` 100 MiB（`aiboard-*` 7 個）、`sessions/` 49 MiB。

| 区分 | 対象 |
| ----- | ----- |
| 移行する（Stage 1） | `state.db`（WAL・SHM 込み、`sqlite3 .backup`）、`sessions/`、`memories/`、`SOUL.md`、`cron/`、`kanban.db`、`projects.db`、`shared-state.db`、`hooks/`、`scripts/`、`plugins/`（`hermes-mobile-app-connector`）、`pairing/`、`platforms/`、`pending/`、`pending_messages/`、`worker-outboxes/`、`bot_relay/`、`attachments/`、`images/`、`composer-pastes/`、`channel_directory.json`、`ui-preferences.json`、`config.yaml`（下記の注意あり） |
| 移行する（Stage 2） | `profiles/aiboard-*` |
| 移さず作り直す | `auth.json`（[10.6](#106-過渡期の-oauth-所有権の決定) の所有権に従って OCI でログインし直す）、`.env`（OCI では SOPS か手入力で作る） |
| 移さない | `cache/`、`logs/`、`runtime/`、`tools/`、`telemetry/`、`audio_cache/`、`image_cache/`、`models_dev_cache.*`、`provider_models_cache.json`、`context_length_cache.yaml`、`.disk_reserve`、`*.lock`、`gateway.pid`・`gateway.sock`・`gateway.lock`・`gateway_state.json`・`processes.json`、`desktop*/`（Desktop アプリ側）、`gateway-connections.json`（クライアント側の接続一覧）、`*.bak-*` |
| 要確認（中身を見て決める） | `installs/`、`photon/`、`state/`、`shared/`、`assets/`、`terminal-sessions/`、`kanban/`、`lsp/`、`webapp/`、`.curator_backups/`、`install_id`、`log_hash_salt`、`cloud_install_accounts.json`、`spawn-ledger.json`、`.hermes_history` |

* `config.yaml` の注意: `web.backend: openai-native` は OCI では managed scope が上書きする。`dashboard.basic_auth` に平文の `password` が入っているので、そのまま移さず、OCI では `hermes webapp password`（scrypt のハッシュを保存）か Nous Portal OAuth で作り直す。`webapp.public_url` は `nixos-desktop` の `:9120` を指す（Tailscale Serve の経路は 2026-12-24 にはなく、2026-12-25 にはある）。
* skills: `~/.hermes/skills` → Home Manager の `home-files` → `/home/pomu/sagyo/agents-private/hermes-skills`（`drwx------ pomu`、分類 16 個に `SKILL.md` 65 個）。リンクは `agent_links`（`props/agents/agent_links.home.nix` の `home.file.".hermes/skills"`）が張る。`homeFileGuard.targets` は `.claude/skills` と pstack の catalog だけで、`.hermes/skills` は含まない。Hermes が書くスキルはリンク越しに `agents-private` へ直接入る。
* `nixos-oci` の `pomu` も `follow_agent_config` を通して `agent_links` を選び、`~/.hermes/skills` は OCI の clone の `hermes-skills` を指す。`nixos-desktop` の `aiboard-*` も `skills.external_dirs` で同じ `~/.hermes/skills` を読むので、Stage 2 までは移動ではなく複製する（[11.3](#113-stage-1default-の移行)）。

### 10.5 Web 検索と本文抽出

* `ddgs` は pyproject の任意の extra で、Nix の `default` パッケージ（`nix/packages.nix`）には入っていない。`web.backend: ddgs` にすると、他の backend へ落ちずに「ddgs package is not installed」を返す。`ddgs` は検索専用なので、共有の `web.backend` にすると `web_extract` も失敗する。実行時の追加インストールは Nix のストアに書けず拒否される。使うなら `extraDependencyGroups = [ "ddgs" ]` 相当でパッケージを作り直す必要がある（未ビルド）。
* Tavily は検索と本文抽出の両方を受け持つ。鍵なしで使うには backend に `tavily` を選ぶことが opt-in で、`web.provider_tier.tavily: free` で鍵があっても鍵なしに固定できる（`plugins/web/tavily/provider.py`、`plugins/web/keyless_mcp.py`）。送るのは検索語（検索）と URL（抽出）である。
* `web.keyless_rescue`（既定 true）は、輪を通らなかった呼び出し（Tavily など）が失敗したとき、exa / parallel / firecrawl / keenable の鍵なしの輪へ 1 回だけ再送する。`web.keyless_fallback: false` でこれも止まる（`tools/web_tools_rescue.py`）。
* `web_extract` に LLM 要約はない（`tools/web_tools.py`）。抽出は必ず外部サービスが行い、ローカルで取得する手段はない。秘密を含む URL とプライベートネットワークの URL は送る前に拒否される。
* 実測（2026-12-24、`nixos-oci`）: Gateway 経由の最初の鍵なし検索が `429 ip_rate_limit_exceeded`（`Retry-After: 60`）で失敗した。続けて手で送った要求は `Retry-After: 600` に延び、`nixos-desktop` からも 429 だった。約 10 分後、使い捨ての `HERMES_HOME` での検索と抽出は成功した（`https://nixos.org/blog/announcements/2026/nixos-2611` とその題名）。鍵なし Tavily は単独では当てにできないので、`keyless_fallback` を `true` に戻した。
* 輪への再送を確かめた（2026-12-24、`nixos-oci`）: 使い捨ての `HERMES_HOME` で `TAVILY_BASE_URL` を閉じたポートに向けて Tavily を失敗させると、検索は `exa` が返し（`served_by: exa`、`rescued_from: tavily`）、抽出も輪から本文を返した。Tavily へ追加の要求は送っていない。
* Tavily の文書（`https://docs.tavily.com/documentation/keyless`）は鍵なしを「free and rate-limited」とだけ書き、回数、IP ごとかどうか、`Retry-After` の延び方を公開していない。無料の API キーは月 1,000 credits。制限中に要求を重ねると `Retry-After` が 60 秒から 600 秒に延びたので、手で再試行しない。
* 未確認: Tavily 側の抽出が内部で LLM を使うかどうか。

### 10.6 過渡期の OAuth 所有権の決定

ユーザーの不在中に、次の安全側の案を選んだ。2026-12-25 の Stage 2 で過渡期は終わり、所有ホストは [4.2](#42-プロバイダ別-oauth--認証所有権最終集約と移行過渡期) の最終状態になった。以下は当時の記録。

* `openai-codex` と `claude-subscription-*` は、Stage 2（`aiboard` 移行）が終わるまで `nixos-desktop` だけでログインを保つ。`aiboard-*` が Stage 2 まで `nixos-desktop` に残り、同じアカウントで OCI にもログインすると旧ログインを失効させ得るため。
* したがって OCI の試験環境と Stage 1 の `default` は、Codex・Claude サブスク以外（Gemini の API Key、`nixos-desktop` のローカルモデル）で動かす。Codex を `default` で使い続けたい場合は、Stage 1 と Stage 2 を同時に行う。
* `nixos-desktop` の `vertexcloud` は SA 鍵ではなく、`key_cmd` の `gcloud auth print-access-token --account=<個人のアカウント>`（Google の OAuth ログイン）で認証するので、OCI では使っていない。使うのは `aiboard-vertex-argon`・`aiboard-vertex-hydrogen`・`aiboard-vertex-neon` で、`default` は使わない。Phase 1b でこの 3 つを OCI へ移すときは、`gcloud` のログインを写さず、[4.2](#42-プロバイダ別-oauth--認証所有権最終集約と移行過渡期) のとおり SA 鍵を SOPS で置く。
* 組み込みの `gemini` プロバイダは `google` プラグインへ移った。上流の flake は `default` パッケージに `version` を渡さず（`nix/hermes-agent.nix` の `version ? "0.0.0"`）、Hermes は install stamp の版を `requires_hermes`（`google` は `>=0.23.6`）と比べるので、Nix 版はどのホストでもプラグインを拒む。`overlays/llm-agents.nix` で固定した input の `pyproject.toml` の版（1.0.6）を渡すように直し、OCI で `hermes plugins install google` を入れた。`gemini`（`GOOGLE_API_KEY`）で `gemini-3-flash-preview` が使える。ただし鍵は無料枠で、`gemini-3-flash` は 1 日 20 回までなので（2026-12-25 に 429 `limit: 20 requests per day on Free Tier`）、普段使いの既定にはできない。鍵は `nixos-desktop` の `~/.hermes/.env` の `GOOGLE_API_KEY` の行を表示せずに OCI の `~/.hermes/.env`（`600`）へ写した。
* `nixos-desktop` の `aiboard-gemini-hydrogen` は組み込みの `gemini` を使う。2026-12-23 20:52 の Hermes 更新で `google` プラグインへの移行が版 `0.0.0` のため失敗し（`~/.hermes/logs`）、このプロファイルは `gemini` を使えない状態にある。2026-12-25 に `nixos-desktop` を `f5d91fa` で switch し（`hermes` は `1.0.6`）、`hermes -p aiboard-gemini-hydrogen plugins install google`（プロファイルの `plugins/` に入る）と Gateway の再起動で直した。同日の `gemini-4-hydrogen` は Google 側の 503（high demand）で、`-m gemini-3-flash-preview` を一度だけ指定した 1 ターンは完了した。
* `nixos-desktop` の Gateway を止めると、Hermes のデスクトップアプリ（`hermes-desktop-1.0.7`、`app-hermes-*.scope`）が同梱の `hermes-agent-1.0.7` で Gateway を起こし直す。2026-12-25 の再起動の後は、固定した `1.0.6` ではなくこの `1.0.7` が `default` と `aiboard-*` を動かしている。アプリを開いている間は、アプリの版が Gateway の版になる。
* `gemini-3.8-flash` と `gemini-flash-latest` は、2026-12-24 に `nixos-desktop` からも OpenAI 互換・ネイティブの両 API で、すぐの 503（high demand）か、150 秒間 1 バイトも返さない応答を返した。Google 側の過負荷で、OCI や Hermes の問題ではない。最初の試験の 116 秒の停止は、この無応答をこちらの `timeout 120` が打ち切ったもの。Hermes はクラウドの無応答を既定で 180 秒（文脈が大きいと最大 300 秒）待ってから `agent.api_max_retries`（3）回まで再試行し、`fallback_providers` が空なので別モデルへは切り替えない。過負荷のモデルを選ぶと失敗の報告まで最大十数分かかる。短くするなら `providers.<id>.stale_timeout_seconds` で設定できるが、思考の長いモデルの正当な沈黙も切るので既定のままにした。

* ユーザーの決定（2026-12-25）: OCI の `default`（普段使いのプロファイル）の既定のモデルは、料金のかからないローカルモデル（`nixos-desktop` の PolyStrata、`qwen4-35b-a3b-gsq-rco-iq3_xxs`）にする。モデルは `hermes model`・Webapp・`/model` で自由に替えられる（managed scope は `model.*` を固定しない）。選べるのは OCI で認証したプロバイダだけで、Codex・Claude サブスクは上の理由で Stage 2 まで入らない。`nixos-desktop` が止まっていると `default` は答えない（対策は後で決める）。
* 経路: PolyStrata は `nixos-desktop` の `127.0.0.1:8080` で待ち、認証を持たない。`serve_local_llm` が門番（[tailnet-web](./tailnet-web.md)）に `http://llm.home.arpa` を足し、`use_local_llm` を選んだホスト（`serve_hermes` が要求する `nixos-oci`）だけに `/v1/chat/completions` と `/v1/models` を通す。Hermes のプロバイダ `local-qwen4` は managed scope に入れた。
* `llm-fallback-router`（`8082`）は、この時点では OCI に出さなかった（Phase 3 で出した。[12.1](#121-3-つのモデル)）。`local-qwen4` にはルーターが行う古いツール出力の省略が効かないので、代わりに `context_length: 65536` を知らせて Hermes に早めに圧縮させる。
* Hermes は `home.arpa` をローカルと見なさず（`agent/model_metadata.py` の `is_local_endpoint`）、無応答をクラウド向けの 180 秒で打ち切るので、`stale_timeout_seconds: 900` を明示した。
* PolyStrata が長いプロンプトの読み込み中に落ちる不具合（2026-12-22 から）は、`HSA_ENABLE_SDMA=0` で避けた（[local-llm](../howtouse/local-llm.md#長いプロンプトで落ちるとき)）。これが無いと、毎回長いプロンプトを送る Hermes の既定には使えない。
* 実測（2026-12-25、`nixos-oci` から）: 読み込み直後の最初の返事は 106 秒、同じ会話の続きは 5 秒、新しい会話は 30 秒。最初だけ約 11,000 トークンのシステムプロンプトを読むため。門番は `/v1/models` を通し、`/health` と `/unload` は 404 にする。

### 10.7 検証の記録

2026-12-24 に行った確認（実測）:

* `nixos-oci` の `pkgs.hermes-agent` を `nixos-oci` 上で `nix build --store ssh-ng://oci-ts --max-jobs 1` でビルドした（成功）。`nixos-desktop` の qemu エミュレーションでのビルドは、ルートの空きが 6 GB しかなく `hermes-webapp` の pnpm が `No space left on device` で止まった。ARM 非対応ではない。`nixos-oci` の nix-daemon は CPU・I/O とも idle 優先度で動き、ビルド中も xsaved は 1 ms で応答した。
* 同じ方法で `nixos-oci` の `system.build.toplevel` をビルドした（成功）。閉包に `/etc/hermes/config.yaml`、`hermes-tailscale-serve.service`、ユーザー単位 `hermes-agent.service` が入っている。
* `bash scripts/check.sh` は全ホストの assertion、`x86_64-linux` の check、rejection、`git diff --check` を通った。
* `nixos-desktop` と `nixos-spin713` は、変更前（`HEAD`）と比べて `environment.etc`、systemd の単位、Home Manager のユーザー単位・`home.file`・`home.activation`・`home.path` が同じで、`system.path` の差は `nixos-version` の `configurationRevision` だけだった。
* managed scope の動作は [10.3](#103-managed-scope-と付属-nix-モジュール) の実測を参照。適用後の実機確認は [11.2](#112-適用と実機確認2026-12-24)。

## 11. Phase 1a の実装と適用手順

### 11.1 実装

* 常駐の Gateway を規則にし（`props/agents/services.dsl`。試験中は `hermes_gateway`、Stage 1 で `serve_hermes` にまとめた）、`nixos-oci` の `pomu` に選んだ。
* `props/agents/serve_hermes.home.nix`: `pomu` のユーザーサービス `hermes-agent.service`。`HERMES_HOME=~/.hermes`、失敗時は `failure_notify` で通知する。
* `props/agents/serve_hermes.nixos.nix`: managed scope（`/etc/hermes/config.yaml`）と、Tailscale Serve の単位 `hermes-tailscale-serve.service`（`https://<nixos-oci の MagicDNS 名>/` → `http://127.0.0.1:9120`）。固定するキーは `fallback_providers: []`、`web.*`（鍵なし Tavily）、`providers.local-qwen4`、`agent.disabled_toolsets: [tts, image_gen, video_gen]`、`stt.enabled: false`、`webapp.{enabled, host: 127.0.0.1, port: 9120}`。
* Webapp の認証は fail-closed になる。`webapp.public_url` が無い間は Host の検査で ts.net からの要求を拒み、`public_url` を入れると認証の設定が無い限り Webapp を起動しない（`apps/docs/content/en/user-guide/features/webapp-auth.md`、`hermes_cli/web_server_boundary.py`）。`public_url` は tailnet の名前を含むので Nix に書かず、適用後に人間が入れる。
* Funnel は使わない。tailnet のポリシー（`props/network/tailnet-policy.hujson`）は `funnel` を `tag:remote-agent-host` にだけ許し、`nixos-oci` にはタグがない（2026-12-24 確認）。

### 11.2 適用と実機確認（2026-12-24）

ユーザーの指示で、エージェントが次を行った。

1. `feat/hermes-oci-architecture` を main へ fast-forward して push し、`nixos-oci` で `nixos-upgrade.service`（`auto_upgrade` と同じ単位）を起動した。GitHub の main から `nixos-system-nixos-oci-26.11.20261220.1fbe61b` に切り替わった（成功）。`nixos-desktop` と `nixos-spin713` は構成が変わらないので switch していない。
2. `hermes-agent.service` は `active`、再起動回数 0。`hermes-tailscale-serve.service` は `active`。`tailscale serve status` は 443 → `http://127.0.0.1:9120` だけで「tailnet only」（Funnel なし）。9120 は `127.0.0.1` だけで待ち受ける。`hermes config get` で固定したキーが managed scope の値を返した。`free -m` の available は 8570 MiB。
3. `public_url` を入れる前は、ts.net 経由の要求を `400 Invalid Host header` で拒んだ。`webapp.public_url` に MagicDNS 名を入れ、`hermes webapp password --username pomu --password-stdin` でパスワード（ユーザーが非公開の入力欄で入れた値）の scrypt ハッシュを保存した。再起動後、ts.net 経由で `/` は `302`（ログインへ）、`/api/sessions` は `401 no_cookie`、`/api/status` は `auth_required: true` を返した。
4. 試験用プロバイダは [10.6](#106-過渡期の-oauth-所有権の決定) の `gemini`。`hermes chat -Q` で 1 ターン完了し、`systemctl --user restart hermes-agent` の後に `-r <session>` で同じセッションを再開して前の返答を引用できた。鍵なし Tavily の結果は [10.5](#105-web-検索と本文抽出)。

### 11.3 Stage 1（`default` の移行）

2026-12-25 に行った。`nixos-desktop` の旧データと移行時の控えは、Stage 2 の後にユーザーの決定で消した。以下は移行したときの記録。

`aiboard-*` は Stage 2 まで `nixos-desktop` に残す。`aiboard` は `hermes -p aiboard-<名前> chat` を起動し、Gateway がなければ `hermes` が自分で起こすので、`default` の移行の影響を受けない。Claude Code・Codex・T3 Code と、その設定を配る `agent_links`・`agent_sync` は `nixos-desktop` と `nixos-spin713` で今のまま使う。

行ったこと:

1. `nixos-desktop` を動かしたまま `hermes backup` で控えを取り、`state.db`・`sessions/`・`memories/`・`SOUL.md` などを許可リストで選んだ。`auth.json`・`.env`・`config.yaml`・`profiles/`（`aiboard-*`）・Webapp の認証は入れていない。
2. 控えに入らないスキル（リンク先の `agents-private/hermes-skills`）を足した。`aiboard` への symlink の 1 個を除く 64 個。
3. 会話の中にあった API キー・GitHub のトークン・秘密鍵を、写す側だけで伏せ字にした（3 件のメッセージ）。クラウドの VM にほかへ入れる鍵を置かないため。
4. `nixos-oci` で `hermes import --force`。`--keep-host` は、控えにないファイル（プラグインなど）を消すので使わない。前もって `~/.hermes/skills` を書き込み可能にする。同梱のスキルは読み取り専用で入っており、上書きに失敗する。
5. `service_host(hermes)` を `nixos-oci` に替え、`nixos-desktop` でも `use_hermes` を選んだ。

結果: 会話 195 件・メッセージ 21,689 件・スキル 64 個。`nixos-oci` の設定・鍵・ログインは変わっていない。

残る制約:

* 移した会話は `nixos-oci` で読めて検索できるが、続きはほとんど書けない（2026-12-25 確認）。Hermes は会話を始めたときのモデルと作業フォルダに会話を結び付ける。サブエージェントを除く会話のうち約 160 件は Codex か Claude のモデルで、Stage 2 まで `nixos-oci` にログインがない。84 件は `nixos-oci` にないフォルダを使う。`local-router` の会話も、当時はプロバイダが無くなったとして拒まれた（`launch_credentials_unavailable`）。
* `nixos-oci` の Hermes は、`nixos-desktop` の端末とファイルを [11.4](#114-手足nixos-desktop-と-nixos-spin713-の操作) の経路で操作する。操作できるブラウザは [専用の Brave](../howtouse/cli-tools/hermes-agent.md#サーバの-hermes-に手元の-pc-のブラウザを操作させる) だけで、`computer_use` には届かない。`WIKI_PATH`（`~/sagyo/llm-wiki`）は移していない。
* T3 Code へは、[11.4](#114-手足nixos-desktop-と-nixos-spin713-の操作) の SSH で `nixos-desktop` の `t3` を実行して渡す。追加の設定は要らない。2026-12-25 に `nixos-oci` の Hermes から小さな作業を 1 件渡して完了した（6 分、ローカルモデル）。そのとき使った `t3-pstack` スキルは、下の作り直しで `nixos-oci` から消した。
* `nixos-oci` のスキルは、2026-12-25 にユーザーの決定で作り直した。Hermes が自分で書いた 19 個を消し、同梱の 44 個と `llm-wiki` だけから始める。`aiboard-*` が使う `agents-private/hermes-skills` はそのままで、Stage 2 で移すかどうかを決める。
* 毎日の控え（`hermes-backup.timer`、7 日分）は同じディスクにある。別の場所への控えは未決定。
* 失敗の通知（`failure_notify`）はデスクトップ通知なので、画面のない `nixos-oci` では届かない（`xsaved_backup` も同じ）。代わりに [12.2](#122-見張りhermes_watch) の見張りがスマホへ知らせる。

### 11.4 手足（`nixos-desktop` と `nixos-spin713` の操作）

2026-12-25 のユーザーの決定: 便利さを優先し、`nixos-oci` の Hermes に `nixos-desktop` を `pomu` として SSH で操作させる（`hermes_hands`）。同日の Phase 3 で `nixos-spin713` にも同じ方法を広げた。

* 専用のユーザーで範囲を絞る案は採らない。`nixos-desktop` では、ほかの AI エージェントがすでに `pomu` として動き、外部の環境からも `remote-agent-dispatch` と SSH で入れる。Hermes だけを絞っても守れる範囲はほとんど変わらない。
* その代わり、`nixos-oci` を失うと `nixos-desktop` の `pomu` も失う。鍵を Hermes 専用に分けたのは、ほかの接続に触れずに止められるようにするためで、できることを狭めるものではない。
* 本来の対策は `nixos-desktop` 側にある。`pomu` から読める鍵とログイン（SSH、SOPS の age 鍵、`gh`・`gcloud`・Codex・Claude、ブラウザ）をエージェントから離すことで、計画は未作成。
* 自律監視（[5 章](#5-24時間自律ループos-隔離と-systemd-timer-fail-closedp0)）にはこの鍵を渡さない。別の OS ユーザーで動かす方針は変えない。

### 11.5 Stage 2（`aiboard` の移行）

2026-12-25 に行った。`service_host(aiboard)` を `nixos-oci` に替え、掲示板と `aiboard-*` 7 プロファイルを移した。使い方は [aiboard](../howtouse/aiboard.md) にある。

* 掲示板の DB と、7 プロファイルの `state.db`・記録を移した。`auth.json`・`.env` は写していない。`~/sagyo/llm-wiki` は git の remote がないので、フォルダごと写した。
* 1 つの Gateway が `default` と 7 プロファイルを受け持つ（`gateway.multiplex_profiles`）。サービスを止めたまま `hermes` を実行すると、systemd の外で別の Gateway が起き、サービスが起動できなくなる。
* Gemini と Vertex AI の鍵は `secrets/hermes.yaml` に置き、`nixos-oci` だけに渡す。Vertex AI は `roles/aiplatform.user` だけを持つサービスアカウントを使う。
* Codex と Claude は `nixos-oci` でログインし直した。同じアカウントの 2 台でのログインを避けるため、写していない。Codex のログインは `default` のものを全プロファイルが使う。
* `aiboard-opus` は、`default` と同じく [Claude Code に会話を任せる](../howtouse/cli-tools/hermes-agent.md#claude-は-claude-code-に丸ごと任せる)。`agents.json` の `max_turns` は、Claude Code の中のツールの回数には効かない。

### 11.6 宣言した設定と、手で入れる設定

`nixos-oci` の Hermes の設定は、managed scope（`/etc/hermes/config.yaml`）と `secrets/hermes.yaml` から決まる。Webapp のアドレスとログインは Gateway の環境変数で渡し、Google の API キーは適用のたびに `~/.hermes/.env` の行へ書く。パスワードを変えるときは、`webapp_env` の `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` を書き換えて適用し、`systemctl --user restart hermes-agent` を実行する。

手で入れるのは次だけ。

* Codex と Claude のログイン（トークンを Hermes と Claude Code が更新する）
* 既定のモデル（固定すると `/model` の変更が戻る）

### 11.7 残っていること

* Vertex AI の 3 体は、Google Cloud のプロジェクトの支出上限に達しているので答えない（403 `Spend cap breached`、2026-12-25）。
* 切り戻し先はもうない。戻すときは、`nixos-oci` の毎日の控え（`~/.local/state/hermes-backup/`、7 日分）から戻す。`aiboard` の掲示板の DB はこの控えに入らない。

## 12. Phase 2 と Phase 3 の実装（2026-12-25）

### 12.1 3 つのモデル

ルーターと `colab-glimmer` を規則 `llm_router` に分け、門番（`llm.home.arpa`）から Hermes にも使わせる。使い方は [local-llm](../howtouse/local-llm.md#colab-glimmer-15-優先自動フォールバックポート-8082) にある。

| Hermes のプロバイダ | モデル | 送り先 |
|---|---|---|
| `local-qwen4` | `qwen4-35b-a3b-gsq-rco-iq3_xxs` | ローカルだけ（ルーターを通らない） |
| `local-router` | `glimmer-or-qwen4` | Colab が動いていれば Colab、いなければローカル |
| `local-router` | `colab-glimmer` | Colab だけ。止まっていれば起動し、動き出してから答える。GPU を借りられなければ 404 で断る |

* 6 章では、常駐の Hermes が CU を使うのを避けるためルーターを出さなかった。Colab は人間が `colab-glimmer` を選ぶか `colab-glimmer start` を実行したときだけ動くので、方針に反しない。既定のモデルと見張りは `local-qwen4` のままにする。
* ブラウザは使わない。[公式の CLI で起動し、SSH でつなぐ](../howtouse/local-llm.md#colab-のセッションを-systemd-のサービスにする)。Google が CLI からの L4 と A100 の要求の多くを断っているので、起動できないことがある（2026-12-25）。それまでは `glimmer-or-qwen4` がローカルの Qwen4 で答え、どうしても要るときはブラウザで借りた GPU を `colab-glimmer attach` で引き渡す。

### 12.2 見張り（`hermes_watch`）

1 時間ごとに `nixos-oci` の異常を調べ、新しいものだけをスマホの Hermes アプリに知らせる。直ってからまた起きたものは、もう一度知らせる。

調べるもの: 失敗したユニット（システムと `pomu`）、ルートディスクの使用率、毎日の控えの古さ、Hermes の Webapp の応答。

| 段 | 動かすユーザー | すること |
|---|---|---|
| `hermes-watch.service` | root | 異常をスクリプトだけで調べ、送る文を先に保存する。最後に `pomu` として `hermes send` で送る |
| `hermes-watch-investigate.service` | 使い捨て（`DynamicUser`） | `gemini-decide` が正常に終わって「要る」と答えたときだけ、`local-qwen4` の Hermes に Web で原因を調べさせる |

* 調査がどう失敗しても、見つけた異常は届く。送れなかった文は残し、次の回に送り直す。
* 調査する側は、`pomu` のホーム・会話・ログイン・`hermes_hands` の鍵が見えず、tailnet・LAN・クラウドのメタデータへ接続できない。ツールは Web の検索と取得だけ。渡すのは異常の一覧と `gemini-decide` の鍵だけで、結果の文は systemd が開いたファイルに書く。
* 異常の一覧（ホスト名、ユニットの名前と説明、数値）は Google に送られる。ログの中身は入れない。
* 調査の文は Web から来た未確認の情報で、通知の会話に残る。続けて Hermes に直させるときは、中身を確かめてから頼む。
* `nixos-oci` ごと止まったときは知らせられない。

権限を広げる Step 2 以降は、運用してから決める。
