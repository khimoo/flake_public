# Gemini Decisions API CLI（gemini-decide）

Gemini Decisions API（`gemini-decision-1`）を端末やスクリプトから直接呼ぶための CLI コマンド（`gemini-decide`）です。文章を生成せず、Yes/No（`noul`）・単一選択（`choice`）・ルーブリック採点（`score`）・最大 1,000 問の並列バッチ判定（`batch`）の較正済み確率と確信度（`confidence`）を JSON で返します。

実装: [gemini_decisions.home.nix](../../props/agents/gemini_decisions.home.nix) · [gemini-decide.py](../../props/agents/gemini-decide.py)

## 前提・有効化

- [hosts/purposes.dsl](../../hosts/purposes.dsl) の `personal_workstation_user` の右辺に `gemini_decisions(m, u)` があり、`nixos-desktop` と `nixos-spin713` の `pomu` で選んでいます。
- API キーは既定で `personal_files` が配る `~/.config/gemini/api-key`（AI Studio 無料枠）を読みます。
- 有料枠や別プロジェクトのキーで実行したい場合は、次の優先順で上書きできます。
  1. `--api-key-file /path/to/key`
  2. 環境変数 `GEMINI_API_KEY`
  3. 環境変数 `GEMINI_DECISIONS_API_KEY_FILE`
  4. 既定の `~/.config/gemini/api-key`

> 無料枠キーを使う場合、送信した入力は Google の製品改善（学習等）に利用される点に注意してください。

## 使い方

### 1. Yes/No 判定（`yesno`）

```sh
# 標準入力または --text から判定
echo "注文したマグカップが割れて届きました" | gemini-decide yesno "商品が破損して届いたか？"

# 確率だけ取り出す（--raw） / しきい値判定で終了コード分岐（--check-threshold）
gemini-decide yesno "破損報告か？" --text "割れていました" --raw
gemini-decide yesno "破損報告か？" --text "割れていました" --check-threshold 0.8 >/dev/null && echo "破損"
```

### 2. 分類・ルーティング（`choice`）

```sh
gemini-decide choice "どのカテゴリか？" \
  --option billing="請求・返金・支払い" \
  --option technical="バグ・エラー・クラッシュ" \
  --option other="その他" \
  --text "PDF出力すると504エラーで落ちる"

# 最有力キーだけ出す
gemini-decide choice "どのカテゴリか？" \
  --option billing="請求" --option technical="技術" \
  --text "二重請求された" --raw
```

### 3. ルーブリック採点（`score`）

```sh
gemini-decide score "対応の緊急度は？" \
  --level "通常問い合わせ" \
  --level "当日中に対応が必要" \
  --level "本番障害のため即時エスカレーション" \
  --text "本番APIが20分間503で決済が全滅しています"
```

### 4. 画像・PDF・音声・動画の直接入力

```sh
# PDF（ページ範囲と解像度を指定）や画像をそのまま渡せる
gemini-decide yesno "手書きの書き込みがあるか？" --file notes.pdf --pages 1-5 --resolution low
gemini-decide yesno "破損が写っているか？" --file photo.jpg --resolution medium

# HTTPS URI / YouTube URL（必要なら MIME=URI で明示）
gemini-decide yesno "炎が映っているか？" --uri "https://www.youtube.com/watch?v=9hE5-98ZeCg" --resolution low
```

### 5. 複数質問の一括判定（`batch`）

共通入力に対して最大 1,000 問を 1 回のリクエストで並列評価します（入力トークン消費は 1 回分）。

```sh
gemini-decide batch --file invoice.pdf --questions '{
  "has_po": {"type": "noul", "instructions": "発注書番号（PO）が含まれるか？"},
  "category": {
    "type": "choice",
    "instructions": "経費カテゴリは？",
    "criteria": {"cloud": "クラウド利用料", "saas": "SaaS購読", "other": "その他"}
  }
}'
```

リクエスト内容だけを送信前に確認したい場合は `--dry-run` を付けます（API キーは出力されません）。

## 設計

- **Python 標準ライブラリのみで完結**: `google-genai` 等の外部パッケージを nixpkgs に追加・追従しなくて済むよう、`urllib.request` で `POST /v1beta/decisions` を直接呼ぶ。
- **`use_ai_agents` や `personal_files` に押し込まない**: 会社 PC（`nixos-work-wsl`）やサーバ（`nixos-oci`）へ不要に入らないよう、独立コンポーネント `gemini_decisions` としてホストごとに選択する。
- **キーの差し替え余地を残す**: ラッパー側で設定する環境変数を `GEMINI_DECISIONS_DEFAULT_KEY_FILE` に分離しているため、将来有料枠キーへ切り替える際も `GEMINI_API_KEY` や `--api-key-file` でそのまま上書きできる。
