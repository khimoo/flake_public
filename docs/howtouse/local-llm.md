# ローカル LLM（PolyStrata Qwen4 + Colab Glimmer フォールバック）

実装: [規則 local_llm](../../props/agents/services.dsl) / [local_llm.nixos.nix](../../props/agents/local_llm.nixos.nix) / [polystrata](../../props/agents/polystrata/default.nix) / [llm-fallback-router](../../props/agents/llm-fallback-router/router.py)

[PolyStrata](https://github.com/simplexai-labs/PolyStrata)（`v0.2.20-poly.16` Linux x64 HIP RDNA2）で **Qwen4-35B-A3B GSQ-RCO IQ3_XXS** を常駐させ、OpenAI / Anthropic 互換の API を `http://127.0.0.1:8080/v1` に出します。[hosts/purposes.dsl](../../hosts/purposes.dsl) で `local_llm(<ホスト>)` を選んだマシンで、システムサービス `polystrata` として動きます。

あわせて [t3code](../../props/agents/t3code.home.nix) がユーザーサービス `llm-fallback-router`（`http://127.0.0.1:8082/v1`）と `colab-glimmer` CLI を入れます。Google Colab 上で動かした Muse Glimmer 1.5 を最優先で使い、Colab が未設定・停止・枠切れのときは自動でローカルの PolyStrata Qwen4（`127.0.0.1:8080`）へフォールバックします。

## 有効にする

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `local_llm(<ホスト>)` を加えて switch します。

```
# hosts/purposes.dsl の選択（抜粋）
local_llm(nixos-desktop)
```

モデル（`Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS` shard 1: 15.5 GB ＋ `Q8_0` PLE table shard 2: 21.8 GB、計 37.3 GB）は `/nix/store` を圧迫しないよう、サービス起動前の `polystrata-fetch-models` が固定の URL と SHA-256 で `/var/lib/polystrata/models/` へ配置・検証します。

すでにダウンロード済みのファイルが手元にある場合は、switch 前に移しておくと再ダウンロードを避けられます。

```sh
sudo install -d -m 0750 -o polystrata -g polystrata /var/lib/polystrata/models
sudo mv /home/pomu/.cache/polystrata-tmp/models/*.gguf /var/lib/polystrata/models/
sudo chown -R polystrata:polystrata /var/lib/polystrata/models
```

## API を呼ぶ

### ローカル PolyStrata Qwen4 直接（ポート 8080）

```sh
curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "qwen4-35b-a3b-gsq-rco-iq3_xxs",
  "messages": [{"role": "user", "content": "17×23 は？"}]
}' | jq -r '.choices[0].message.content'
```

nixos-desktop（RX 6600 8 GB、Threadripper 1950X、RAM 47 GiB）での実測目安です。

| 動作 | 速さ |
|---|---|
| 初回読み込み | 約 32 秒（131,072 コンテキスト、VRAM に約 3,800 experts 常駐） |
| 初回プロンプト処理（18.6K トークン） | 約 200 トークン/秒 |
| 2 ターン目以降の KV 再利用 | 数百 ms（差分のみ処理） |
| 生成（コード・ツール呼び出し） | 35〜54 トークン/秒（97K トークン時でも 42〜49 トークン/秒） |

### Colab Glimmer 1.5 優先・自動フォールバック（ポート 8082）

1. `colab-glimmer notebook` が表示する [glimmer-1.5-colab.ipynb](../../props/agents/llm-fallback-router/glimmer-1.5-colab.ipynb) を Google Colab にアップロードし、L4（24 GB）または A100（40/80 GB）ランタイムでセル 1〜4 を実行します。
2. セル 4 末尾に出るコマンドを端末で実行します（T3 Code の再起動は不要です）。

```sh
colab-glimmer set 'https://xxxx.trycloudflare.com' 'sk-glimmer-...'
colab-glimmer status
```

3. 使い終わったら Colab のランタイムを切断して CU 消費を止め、必要なら `colab-glimmer clear` を実行します。Colab が停止・応答不能になると、`llm-fallback-router` は 30 秒クールダウン付きで自動的にローカル Qwen4（`127.0.0.1:8080`）へ切り替わります。

## 動いているか確かめる

```sh
systemctl status polystrata
journalctl -u polystrata -f
curl -s http://127.0.0.1:8080/health | jq .

systemctl --user status llm-fallback-router
colab-glimmer status
```

## GPU の共用

`polystrata` は RX 6600 の VRAM の大部分（約 7.8 GB）をエキスパートキャッシュに確保して常駐します。`gpu-queue` のジョブ（`xsaved` の画像処理など）やゲーム、あるいは別 VLM と同時に GPU を使う場合は、一時的に `sudo systemctl stop polystrata` で止めるか、`xsaved-process.timer` / `xsaved-frames.timer` と時間をずらして運用します。

## Hermes から使う

`polystrata` は 8080 番で OpenAI 互換 API（コンテキスト 131,072）を出すため、設定を変えずに以下で接続できます。

```sh
hermes --provider llamacpp -m qwen4-35b-a3b-gsq-rco-iq3_xxs
```

常時使う場合は `~/.hermes/config.yaml` に書きます。

```yaml
model:
  provider: llamacpp
  default: qwen4-35b-a3b-gsq-rco-iq3_xxs
  base_url: http://127.0.0.1:8080/v1
```

## OpenCode と T3 Code から使う

`~/.config/opencode/opencode.json`（OpenCode 2 書式）にローカル PolyStrata（`8080`）とフォールバックルーター（`8082`）を登録します。

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "polystrata": {
      "name": "PolyStrata (local)",
      "package": "@ai-sdk/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:8080/v1",
        "timeout": false,
        "headerTimeout": false,
        "chunkTimeout": false
      },
      "models": {
        "qwen4-35b-a3b-gsq-rco-iq3_xxs": {
          "name": "Qwen4 35B-A3B GSQ-RCO IQ3_XXS (local)",
          "capabilities": {
            "tools": true,
            "input": ["text"],
            "output": ["text"],
            "reasoning": { "supported": true, "effort": ["low", "medium", "high", "xhigh"] }
          },
          "limit": { "context": 131072, "output": 32768 }
        }
      }
    },
    "local-router": {
      "name": "Colab Glimmer -> Local Qwen4 Router",
      "package": "@ai-sdk/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:8082/v1",
        "timeout": false,
        "headerTimeout": false,
        "chunkTimeout": false
      },
      "models": {
        "glimmer-or-qwen4": {
          "name": "Muse Glimmer 1.5 (Colab) -> Qwen4 35B (local fallback)",
          "capabilities": {
            "tools": true,
            "input": ["text"],
            "output": ["text"],
            "reasoning": { "supported": true, "effort": ["low", "medium", "high", "xhigh"] }
          },
          "limit": { "context": 131072, "output": 32768 }
        }
      }
    }
  },
  "agents": {
    "title": { "model": "polystrata/qwen4-35b-a3b-gsq-rco-iq3_xxs#low" }
  }
}
```

[T3 Code](t3code.md) の `pstack-t3`（`$poteto-mode`）では、作業者ロールに `opencode/local-router/glimmer-or-qwen4` を割り当てておくと、Colab 稼働中は Glimmer 1.5、Colab 停止時はローカル Qwen4 が自動で作業者として動きます。

## やめる

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択から `local_llm(nixos-desktop)` を消して switch します。`/var/lib/polystrata` のモデルファイル（37.3 GB）は自動では消えないので、不要なら `sudo rm -rf /var/lib/polystrata` で削除します。

## 設計

### モデル本体を `/var/lib/polystrata` に置く

37.3 GB の GGUF を `fetchurl` で `/nix/store` へ入れると、モデル更新のたびに 74 GB 以上の空き容量が必要になり、ルートディスクを圧迫します。そのためバイナリ・Python 環境・起動スクリプトだけを Nix store で宣言的に固定し、モデル本体は `polystrata-fetch-models` が固定 URL と SHA-256 検証付きで `/var/lib/polystrata/models` に管理します。

### フォールバックをルーター層で吸収する

`pstack-t3` の `roles.json` の `backups` は usage limit エラー時かつ別プロバイダ間でのみ動作するため、Colab ランタイム切断や同一 OpenCode プロバイダ内での切替には使えません。ローカルの `llm-fallback-router`（`127.0.0.1:8082`）で Colab → ローカル Qwen4 の優先順位と動的 URL 切替を吸収することで、T3 Code を再起動せずに安全に切り替えられます。
