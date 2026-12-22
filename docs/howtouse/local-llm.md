# ローカル LLM（Muse Glimmer 1.5）

実装: [規則 local_llm](../../props/agents/services.dsl) / [local_llm.nixos.nix](../../props/agents/local_llm.nixos.nix) / [llama-cpp-glimmer](../../props/agents/llama-cpp-glimmer/default.nix)

Muse Glimmer 1.5 30B を llama.cpp の `llama-server` で動かし、OpenAI 互換の API を `http://127.0.0.1:8080/v1` に出します。[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択で `local_llm` を選んだマシンで、システムのサービス `llama-cpp` として常駐します。API は同じマシンからだけ使えます。

## 有効にする

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `local_llm(<ホスト>)` を加え、GPU に載せる層の数を [hosts/facts.dsl](../../hosts/facts.dsl) の事実 `local_llm_gpu_layers(<ホスト>)` に書きます。規則が `unsafe` の引数で値を渡します。値の決め方は[設計](#gpu-に載せる層の数)にあります。

```
# hosts/purposes.dsl の選択（抜粋）
local_llm(nixos-desktop)

# hosts/facts.dsl の事実
local_llm_gpu_layers(nixos-desktop) = 8
```

モデルは 3 ファイルで 19GB あります。switch のときに `fetchurl` が Hugging Face から取得します。ダウンロード済みのファイルがあるときは、先に Nix store へ入れると再取得を避けられます。ファイル名を変えずに追加すると、`fetchurl` と同じストアパスになります。

```sh
nix-store --add-fixed sha256 Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf
```

追加したファイルは、switch するまでどの世代からも参照されません。週次の GC に消される前に switch してください。

## API を呼ぶ

```sh
curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "muse-glimmer-1.5",
  "messages": [{"role": "user", "content": "17×23 は？"}],
  "reasoning_effort": "low"
}' | jq -r '.choices[0].message.content'
```

- API キーは不要です。キーを必須にするクライアントには適当な文字列を渡します。
- `reasoning_effort` は `low`、`medium`、`high`、`xhigh` です。省略すると `xhigh` になり、答えが出るまで長くかかります。
- 画像入力とツール呼び出しに対応します。
- ブラウザで開いたページからの要求は拒否します。
- 要求は 1 件ずつ処理します。同じ書き出しのプロンプトは保存した文脈から復元し、差分だけを処理します。

nixos-desktop（RX 6600 8GB、Threadripper 1950X）での速さの目安です。

| 動作 | 速さ |
|---|---|
| 休止後の最初の要求（モデルの読み込み） | 30〜50 秒。ほかの負荷と重なると 2 分半 |
| プロンプトの処理 | 1,024 トークンごとに約 9 秒（100 トークン/秒前後）。短いプロンプトでも約 9 秒、6 万トークンで約 10 分 |
| 生成、コードやツール呼び出し | 2.3〜4.2 トークン/秒 |
| 生成、日本語の文章 | 1.4〜2.7 トークン/秒 |

## 動いているか確かめる

```sh
systemctl status llama-cpp
curl -s http://127.0.0.1:8080/v1/models | jq -r '.data[].id'
journalctl -u llama-cpp -f
```

`/v1/models` が `muse-glimmer-1.5` を返せば、サーバーは要求を受け付けています。モデルは最初の要求で読み込まれます。

数千トークンのプロンプトの処理が 20 トークン/秒を下回るときは、計算用の作業領域かモデルが VRAM からあふれています。ほかのプログラムが VRAM を使っているか、`local_llm_gpu_layers` が多すぎます。短いプロンプトは 1,024 トークンに満たなくても約 9 秒かかるので、この目安には使えません。

## GPU の共用

2 分使わないとモデルを降ろし、VRAM を空けます。そのときの文脈は `/var/cache/llama-cpp` に 4GB まで残り、次の要求で復元されます。この中身は会話の平文です。

`gpu-queue` のジョブ（`xsaved` など）やゲームが同時に GPU を使うと、モデルが VRAM から追い出され、プロンプトの処理が 10 分の 1 まで遅くなります。相手が終わっても自然には戻りません。2 分待って降ろすか、`sudo systemctl restart llama-cpp` で戻します。`gpu-queue` は、このサーバーが GPU を使っていることを知りません。

## Hermes から使う

`~/.hermes/config.yaml` の `model` を次のようにします。`llamacpp` は、Hermes の custom provider の別名です。

```yaml
model:
  provider: llamacpp
  default: muse-glimmer-1.5
  base_url: http://127.0.0.1:8080/v1
```

普段のモデルを変えずに一時的に使うときは、設定を変えずに `hermes --provider llamacpp -m muse-glimmer-1.5` を実行します。Hermes が 8080 番のサーバーを自分で見つけます。

Hermes はコンテクストが 64,000 トークン未満のモデルを拒否します。このサーバーは 131,072 と答えるので、`context_length` を書く必要はありません。

## OpenCode と T3 Code から使う

`~/.config/opencode/opencode.json` に次を書きます。OpenCode 2 の書式です。OpenCode 1 の `provider` キーは無視されます。

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "llamacpp": {
      "name": "llama.cpp (local)",
      "package": "@ai-sdk/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:8080/v1",
        "timeout": false,
        "headerTimeout": false,
        "chunkTimeout": false
      },
      "models": {
        "muse-glimmer-1.5": {
          "name": "Muse Glimmer 1.5 30B (local)",
          "capabilities": {
            "tools": true,
            "input": ["text", "image"],
            "output": ["text"],
            "reasoning": { "supported": true, "effort": ["low", "medium", "high", "xhigh"] }
          },
          "limit": { "context": 131072, "output": 32768 }
        }
      }
    }
  },
  "agents": {
    "title": { "model": "llamacpp/muse-glimmer-1.5#low" }
  }
}
```

`headerTimeout` と `chunkTimeout` の既定値は 5 分です。長いプロンプトの処理はそれを超えるので、`false` にします。
`agents.title` は、セッションの題名づくりの推論を軽くします。OpenCode は本題より先に題名を作るので、指定しないと最初の返事が約 3 分遅れます。

端末では `opencode -m llamacpp/muse-glimmer-1.5` で起動します。[T3 Code](t3code.md) では、設定の Providers で OpenCode を有効にし、モデルに `llamacpp/muse-glimmer-1.5` を選びます。T3 Code は OpenCode を自分で起動し、上の設定ファイルを読ませます。

## やめる

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択から `local_llm(nixos-desktop)` を消し、[hosts/facts.dsl](../../hosts/facts.dsl) の事実 `local_llm_gpu_layers(nixos-desktop)` も外して switch します。モデルは、参照する世代がなくなった後の GC で消えます。会話の保存データは残るので、要らなければ `sudo rm -rf /var/cache/private/llama-cpp` で消します。

## llama.cpp の差し替えを外す

nixpkgs の `llama-cpp` が Muse Glimmer 1.5 を読めるようになったら、[llama-cpp-glimmer](../../props/agents/llama-cpp-glimmer/default.nix) を消し、`local_llm.nixos.nix` の `package` を `../llama-cpp-vulkan` に替えます。外せる条件は、そのファイルの先頭にあります。switch した後、API で画像入力とツール呼び出しを試します。

## 設計

### システムのサービスにする

nixpkgs の `services.llama-cpp` を使い、`DynamicUser` と systemd のサンドボックスの中で動かします。モデルはストアパスとして渡すので、サービスはホームを読みません。

GPU を順番に使う仕組みの `gpu-queue` には載せていません。`gpu-queue` が貸し出せるサーバーは一つで、PLaMo の翻訳が使っています。貸し出しは 15 分で止まるので、長いプロンプトの処理（6 万トークンで約 10 分、GPU を取り合うと 20 分以上）が途中で切れます。その代わり、上の[GPU の共用](#gpu-の共用)の制約があります。

### モデルを fetchurl で固定する

モデルの取得元を Hugging Face の revision と sha256 で固定し、ほかのホストでも同じファイルを取得できるようにしています。ユーザーが選んだ方式です。代わりに、初めての switch で 19GB を取得し、モデルを替えた世代を残す間は古いモデルもストアに残ります。

### llama.cpp を差し替える

nixpkgs 26.11（`d33083e`）の `llama-cpp` は b12359 で、Muse Glimmer 1.5 のトークナイザ inkling2 を読めず、このモデルの画像入力にも対応していません。このため上流の `f863e43` を、nixpkgs のパッケージ定義のまま Vulkan を有効にしてビルドします。

### GPU に載せる層の数

モデルは 52 層あり、8GB の VRAM には全部を載せられません。層を増やすほど生成は速くなりますが、プロンプトの処理に使う作業領域（約 740 MiB）が VRAM に入らなくなります。作業領域がメインメモリにあふれると、プロンプトの処理は 93 から 17 トークン/秒に落ち、その後も戻りません。RX 6600 では、8 層なら収まり、11 層ではあふれました。ドラフターの ubatch を 64 に小さくしているのも、この作業領域を VRAM に残すためです。

別の GPU では、`local_llm_gpu_layers` を増やしながら、長いプロンプトの処理の速さを確かめて決めます。ホストごとの値はこの層の数だけです。CPU のスレッド数は、llama.cpp の既定値（物理コアの数）に任せます。

### DFlash-2 のドラフターを使う

ドラフターなしの生成は、15 層を載せても 1.2 トークン/秒前後でした。ドラフターで先の 4 トークンを予測すると、コードで 2.3〜4.2 トークン/秒になります。日本語の文章は予測が当たりにくく、1.4〜2.7 トークン/秒にとどまります。
