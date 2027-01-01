# ローカル LLM（PolyStrata の Qwen4・Gemma 4 + Colab Glimmer フォールバック）

実装: [規則 local_llm](../../props/agents/services.dsl) / [local_llm.nixos.nix](../../props/agents/local_llm.nixos.nix) / [polystrata.nixos.nix](../../props/agents/polystrata.nixos.nix) / [local_llm.home.nix](../../props/agents/local_llm.home.nix) / [llm_router.home.nix](../../props/agents/llm_router.home.nix) / [polystrata](../../props/agents/polystrata/default.nix) / [llm-fallback-router](../../props/agents/llm-fallback-router/router.py) / [glimmer-colab.py](../../props/agents/llm-fallback-router/glimmer-colab.py)

[PolyStrata](https://github.com/simplexai-labs/PolyStrata)（`v0.2.20-poly.18` Linux x64 HIP RDNA2）で **Qwen4-35B-A3B GSQ-RCO IQ3_XXS** と **Gemma 4 26B-A4B QAT UD-Q4_K_XL** を動かし、OpenAI / Anthropic 互換の API を `http://127.0.0.1:8080/v1` に出します。[hosts/purposes.dsl](../../hosts/purposes.dsl) で `local_llm(<ホスト>)` を選んだマシンで、システムサービス `polystrata` として動きます。8080 番で要求を受け、[GPU の順番](#gpu-の共用) に並べるのは、`service_user(local_llm)` のユーザーサービス `polystrata-gate` です。会社 PC の WSL では、NVIDIA の GPU で Qwen4 だけを動かす `local_llm_wsl` を選びます（[会社 PC の NixOS-WSL](./wsl.md#ローカルのモデルを動かす)）。

あわせて [規則 llm_router](../../props/agents/services.dsl)（`serve_local_llm` が要求する）がユーザーサービス `llm-fallback-router`（`http://127.0.0.1:8082/v1`）と `colab-glimmer` CLI を入れます。Google Colab 上で動かした Muse Glimmer 1.5 を最優先で使い、Colab が止まっているときは自動でローカルの PolyStrata Qwen4（`127.0.0.1:8080`）へフォールバックします。

## 有効にする

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `local_llm(<ホスト>)` を加えて switch します。

```
# hosts/purposes.dsl の選択（抜粋）
local_llm(nixos-desktop)
```

モデル（`Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS` shard 1: 15.5 GB ＋ `Q8_0` PLE table shard 2: 21.8 GB、計 37.3 GB。`gemma-4-26B-A4B-it-qat-UD-Q4_K_XL` と下書き用の `mtp-gemma-4-26B-A4B-it-Q8_0`: 14.7 GB。合計 52 GB）は `/nix/store` を圧迫しないよう、サービス起動前の `polystrata-fetch-models` が固定の URL と SHA-256 で `/var/lib/polystrata/models/` へ配置・検証します。

すでにダウンロード済みのファイルが手元にある場合は、switch 前に移しておくと再ダウンロードを避けられます。ダウンロードが systemd の開始の制限時間（90 秒）を超えると、サービスは一度失敗し、再起動して続きから取ります。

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

### Gemma 4 と Qwen4 の切り替え

`model` に `gemma-4-26b-a4b-qat-ud-q4_k_xl` を指定すると、Gemma 4（32,768 コンテキスト）が答えます。[Claude の返信の書き直し](#claude-の返信を日本語に書き直す) が使います。

GPU に載るモデルは一度に 1 つで、要求の順番が来たときに切り替えます。要求は届いた順に 1 件ずつ答えるので、片方のモデルが使われ続けても、もう片方の順番は来ます。

Gemma 4 の速さは、RX 6600 で毎秒 30〜35 トークンです。読み込みは、ファイルが RAM のキャッシュに残っていれば約 10 秒です（2026-12-25）。

### Colab Glimmer 1.5 優先・自動フォールバック（ポート 8082）

モデル名で送り先を選びます。

| モデル | 送り先 |
|---|---|
| `glimmer-or-qwen4` | Colab が動いていれば Colab、いなければローカル |
| `colab-glimmer` | Colab だけ（止まっていれば起動し、動き出してから答える） |
| `local-qwen4` | ローカルだけ |

Colab の起動にブラウザは要りません。`colab-glimmer` を選んで話しかけるか、端末で起動します。

```sh
colab-glimmer start            # 数分かかる
colab-glimmer status
colab-glimmer stop             # すぐに止める
colab-glimmer stop --if-idle   # ほかの要求が推論中なら止めない
```

- 起動中は CU を使います。最後の要求から 20 分たつと、Colab 側で自分から止まります。PC が落ちても止まります。
- `glimmer-or-qwen4` は、CU を使わないように、Colab を起動しません。
- L4 を借りられないときは、`colab-glimmer` は HTTP 404 で断ります。`glimmer-or-qwen4` を選んでおけば、ローカルの Qwen4 が答えます。
- 起動の経過は `journalctl --user -u colab-glimmer` に出ます。
- 会社のデータや機密情報を含む作業には使いません。

### L4 を借りられないとき

2026 年 11 月の終わりから、Google は公式 CLI からの L4 の要求の多くを 503 で断っています（[google-colab-cli#282](https://github.com/googlecolab/google-colab-cli/issues/282)）。どうしても Glimmer を使うときは、ブラウザで借りた GPU を引き渡します。

1. [Colab](https://colab.research.google.com/) で新しいノートブックを開き、ランタイムのタイプを L4 か A100 にして「接続」を押します。セルは実行しません。
2. 端末で `colab-glimmer attach` を実行します。

引き渡したランタイムは、Glimmer と一緒に止まります。ほかの作業に使っているランタイムは引き渡さないでください。

Colab へのログインは、使うマシンごとに 1 回だけ要ります。

```sh
colab-glimmer login   # ログイン済みなら CU の残りを表示する
```

### 長いツールの往復を縮める

ルーターは、クライアントに 65,536 トークンのコンテキストを知らせます。会話の推定トークン数がバックエンドごとの上限を超えると、古いツール出力を先頭の抜粋と `[omitted <N> chars of earlier tool output by llm-fallback-router]` に置き換えてから転送します。システムプロンプト、ユーザーとアシスタントの発言、直近のメッセージは変えません。モデルが古い出力をもう一度必要とするときは、ツールを呼び直します。

置き換えたとき、またはバックエンドがエラーを返したときは、ログに1行出ます。

```sh
journalctl --user -u llm-fallback-router | grep -E 'masked|HTTP 4'
```

しきい値は環境変数 `COLAB_GLIMMER_MASK_TRIGGER_TOKENS` / `COLAB_GLIMMER_MASK_TARGET_TOKENS`（Colab）と `LOCAL_QWEN4_MASK_TRIGGER_TOKENS` / `LOCAL_QWEN4_MASK_TARGET_TOKENS`（ローカル）で変えられます。既定値は [router.py](../../props/agents/llm-fallback-router/router.py) にあります。変えるときは [llm_router.home.nix](../../props/agents/llm_router.home.nix) の `llm-fallback-router` の `Environment` に足して switch します。

## 動いているか確かめる

```sh
systemctl status polystrata
journalctl -u polystrata -f
systemctl --user status polystrata-gate
curl -s http://127.0.0.1:8080/health | jq .
gpu-queue status   # GPU の順番を待っている処理と、待っている理由

systemctl --user status llm-fallback-router
colab-glimmer status
```

## GPU の共用

GPU を使う処理は、[GPU Queue](../../projects/gpu-queue/README.md) の列に並び、並んだ順に 1 つずつ動きます。LLM への要求、[xsaved](xsaved.md#定期実行) の計算、[貼り付けの翻訳](../../projects/plamo-translate/README.md)、[mimikopi-gpu](cli-tools/mimikopi-env.md#使い方) が同じ列を使います。

- LLM への要求は、1 件ごとに列に並びます。答え終わると、次の処理が始まります。
- `polystrata` は最初の要求でモデルを読み込み、RX 6600 の VRAM の大部分（約 7 GB）を使います。答え終わってもモデルを載せたままにし、次の処理の VRAM が足りないときに降ろします。
- `xsaved` は、計算を短く区切り、区切りごとに並び直します。LLM への要求は、今の区切りが終わると順番が来ます。
- 貼り付けの翻訳は、待ちません。列が空で VRAM も空いていれば 8B、そうでなければ CPU の 2B で訳します。`polystrata` がモデルを載せている間も 2B です。2B は 770 文字の英文に約 30 秒かかります。

ポート 8090 は `polystrata` 自身のポートです。ここに直接送った要求は、列に並びません。

列に並んだ処理を止めるには、`gpu-queue status` で番号を調べ、`gpu-queue cancel <番号>` を実行します。`polystrata` が応答しない間は、どの処理も始まりません。`status` の待っている理由が `the VRAM probe` で始まり、消えないときは、`sudo systemctl restart polystrata` で起動し直します。

### ゲームの間は GPU を空ける

[GameMode](../../props/media/gamemode.home.nix) が有効になると、`gamemode` というタスクが列に並びます。順番が来ると `polystrata` のモデルを降ろし、GameMode が終わるまで列を押さえます。その間、ほかの GPU の処理は待ちます。Claude の返信の翻訳も待つので、すぐに読むときは `claude-translator plamo` に切り替えます。

GameMode を有効にする方法は、起動するものごとに違います。

| 起動するもの | 方法 |
|---|---|
| Steam のゲーム | ゲームごとに、起動オプションに `gamemoderun %command%` を書く。書かないゲームは、列を押さえない |
| Epic Games Store のゲーム | 設定は要らない。[heroic.home.nix](../../props/media/heroic.home.nix) が Heroic の既定のゲーム設定で GameMode を有効にする。外すときは、Heroic でゲームごとに切る |
| Minecraft | 設定は要らない。[minecraft.home.nix](../../props/media/minecraft.home.nix) が Prism Launcher の Feral GameMode を有効にする |
| Blender | 設定は要らない。起動している間、ずっと有効になる |

ゲームは順番を待たずに始まります。先に並んでいた処理は、ゲームと同時に最後まで動きます。

ゲーム中に列を空けるには、`gpu-queue status` で `gamemode` の番号を調べ、`gpu-queue cancel <番号>` を実行します。次に GameMode が有効になるまで、列を押さえません。

### モデルを手で降ろす

次のコマンドでモデルを降ろします。次の要求で読み込み直します。

```sh
curl -X POST -H 'Content-Type: application/json' -d '{}' http://127.0.0.1:8080/unload
```

モデルを降ろしても、読み終えた会話の状態は `/var/lib/polystrata/conversations`（上限 8 GiB、`polystrata` ユーザーだけが読める）に残ります。続きの要求は、増えた分だけを読みます。GPU が空いていれば、約 10,000 トークンの会話の続きは、モデルの読み込みを含めて約 10 秒で返ります（2026-12-25、RX 6600）。翻訳や計算が GPU を使っている間は、その終わりを待ちます。

2B のモデルは、手で `~/.local/share/plamo/` に置きます。

```sh
curl -L -o ~/.local/share/plamo/plamo-3-translate-2b-Q4_K_M.gguf \
  https://huggingface.co/pfnet/plamo-3-translate-2b-GGUF/resolve/main/plamo-3-translate-2b-Q4_K_M.gguf
systemctl --user restart plamo-cpu
```

### 必要な VRAM を測る

それぞれの処理は、宣言した量の VRAM が空いてから始まります。今の値は、どれも仮の値です。検証用のデータでは動きましたが、実際のデータでの最大の使用量は測っていません。小さすぎると、処理が VRAM 不足で失敗します。大きすぎると、その処理が列の先頭で待ち続け、後ろの処理も始まりません。

1. [xsaved の計算を止め](xsaved.md#gpu-を空ける)、上の `/unload` でモデルを降ろします。`gpu-queue status` の列が空になったことを確かめます。
2. VRAM の使用量の最大値を表示します。最初の値が、処理を始める前の使用量です。

   ```sh
   while sleep 0.2; do cat /sys/bus/pci/devices/0000:43:00.0/mem_info_vram_used; done |
     awk '$1 > max { max = $1; print int(max / 1048576), "MiB"; fflush() }'
   ```

3. 別の端末で、測る処理をいちばん大きい入力で実行します。
4. 最大値から最初の値を引き、余裕を足した値を宣言に書いて switch します。

PolyStrata は空いている VRAM に合わせて載せる量を変えるので、最大値からは決まりません。モデルを読み込めて、必要な長さの会話に答えられる、いちばん小さい空きを探します。

| 処理 | 宣言 |
|---|---|
| PolyStrata の読み込み | [local_llm.nix](../../props/agents/local_llm.nix) の `load_vram_mib` |
| PLaMo の 8B | [plamo_server.home.nix](../../props/agents/plamo_server.home.nix) |
| xsaved の計算 | [collect_xsaved.home.nix](../../props/xsaved/collect_xsaved.home.nix) |
| mimikopi-gpu | [mimikopi.home.nix](../../props/media/mimikopi.home.nix) |

GPU を取り替えたときは、[hosts/facts.dsl](../../hosts/facts.dsl) の `gpu_device` と `gpu_id` も変えます。`gpu_device` には、`ls /sys/bus/pci/devices/*/mem_info_vram_used` で調べたディレクトリを書きます。`gpu_id` には、そのディレクトリの `vendor` と `device` の値を `1002:73ff` の形で書きます。Niri の描画に使う GPU は、同じファイルの `compositor_gpu_device` で変えます。アプリごとの GPU の選び方は [GUI アプリの管理](gui-apps.md#アプリが描く-gpu-を選ぶ) にあります。

## Claude の返信を日本語に書き直す

[hosts/purposes.dsl](../../hosts/purposes.dsl) で `translate_claude(<ホスト>, <ユーザー>)` を選ぶと、[claudish-to-english](https://github.com/gvzdv/claudish-to-english) が Gemma 4 で、Claude Code の返信、質問の画面、T3 Code の `send_to_user` の文章を日本語に書き直します。フックは、この選択が [`~/.claude/settings.json` に登録します](agent-config.md#claude-の同期方針)。設定 repo の `claude/settings.json` には書きません。

- 書き直すのは、端末、T3 Code、[Hermes](cli-tools/hermes-agent.md#claude-のモデルで使う) で開いたセッションの返信です。`claude -p` とサブエージェントの返信は、そのまま出します。
- GPU をほかの処理が使っている間は、順番が来るまで待ちます。その間、返信は表示されず、Claude も次の作業に進みません。24 時間近く（86000 秒）待っても順番が来なければ、英語のまま出します。待たずに続けるには、[PLaMo に切り替えます](#gpu-を待たずに作業を続ける)。
- `/claudish off` で止め、`/claudish on` で戻します。待っている返信には効きません。`/claudish last` は、直前の返信の原文を出します。ほかの操作は `/claudish` で確かめられます。
- `polystrata` が動いていないときは、すぐに原文を出します。

待つ時間は [rewriter.nix](../../props/agents/rewriter.nix) で変えます。claudish が待つ時間（`claudish_timeout_seconds`、86000 秒）は、Claude Code と Hermes が claudish を待つ時間（`caller_timeout_seconds`、86400 秒）より短くします。長くすると、待っている途中で打ち切られ、返信の最後の部分だけが英語で出ます。

GPU のない Hermes のホストでは、代わりに `translate_hermes(<ホスト>, <ユーザー>)` を選びます。同じフックが動き、Gemma 4 には `llm.home.arpa` でつなぎます。PLaMo のサーバが無いので `claude-translator` は入りません。待たずに英語のまま読むときは、そのホストで `claudish-ctl off` を実行します。

### GPU を待たずに作業を続ける

ほかの処理に GPU を使いながら Claude と作業するときは、端末で [PLaMo](../../projects/plamo-translate/README.md) に切り替えます。

```sh
claude-translator plamo   # PLaMo で訳す。GPU の順番を待っている返信も、すぐに PLaMo で出す
claude-translator gemma   # Gemma 4 に戻す
claude-translator         # 今どちらを使うかを表示する
```

PLaMo は、GPU をすぐに使えなければ、CPU の 2B のモデルで訳します。訳の質は Gemma 4 より落ちます。切り替えは、戻すまですべてのセッションに効きます。Claude が返信を待っていないときは、`/translator plamo` でも切り替えられます。

訳語をそろえるため、PLaMo には、あなたの発言と、それまでの英文と訳も渡します。これらの記録は `$XDG_RUNTIME_DIR/plamo-hook/` にあり、ログアウトすると消えます。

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

## 長いプロンプトで落ちるとき

カーネルのログに `amdgpu` の `page fault` と `Faulty UTCL2 client ID: SDMA0` が出てエンジンが落ちる不具合が、RX 6600 で起きます（2026-12-22 から）。[local_llm.nixos.nix](../../props/agents/local_llm.nixos.nix) の `HSA_ENABLE_SDMA=0` で避けています。2026-12-25 の約 13,400 トークンのプロンプトの試験では、設定なしは `v0.2.20-poly.16`・`poly.17` とも 1 回目で落ち、設定ありの `poly.16` は 4 回続けて成功しました（1 回 81〜87 秒）。

`poly.17` の HIP 版は使いません。すべての要求が失敗します（[#1066](https://github.com/simplexai-labs/PolyStrata/issues/1066)、`poly.18` で修正）。`poly.16` では会話の状態をディスクに残しません。使用中の会話が保存されず（#705）、古い状態を戻すことがあります（#901）。

## ほかのホストから使う

[hosts/purposes.dsl](../../hosts/purposes.dsl) で `use_local_llm(<ホスト>)` を選び（`t3code` と `serve_hermes` は自動で要求します）、そのホストと `service_host(local_llm)` のホストを switch すると、`http://llm.home.arpa/v1` で PolyStrata を、`http://llm.home.arpa/router/v1` でルーターを使えます。選んでいないホストは門番が 403 で断ります（[tailnet-web](../architecture/tailnet-web.md)）。通すのは `/v1/chat/completions` と `/v1/models` だけです。

## T3 Code から使う

[t3code.home.nix](../../props/agents/t3code.home.nix) が、次の 2 つのプロバイダを Pi（`~/.pi/agent/models.json`）と OpenCode（`~/.config/opencode/opencode.json`）に登録します。`t3code` を選んだどのホストも、[`service_host(local_llm)` のホスト](#ほかのホストから使う)のモデルを使います。そのホストが止まっている間は使えません。

- `polystrata`（`http://llm.home.arpa/v1`）: `qwen4-35b-a3b-gsq-rco-iq3_xxs`（PolyStrata 直接）
- `local-router`（`http://llm.home.arpa/router/v1`）: `glimmer-or-qwen4`（Colab Glimmer 1.5 優先 → ローカル Qwen4 自動フォールバック）と `colab-glimmer`（Colab だけ。止まっていれば起動する）

[T3 Code](t3code.md) の `pstack-t3`（`$poteto-mode`）で作業者ロールに `local-router` のモデルを割り当てておくと、Colab 稼働中は Glimmer 1.5、Colab 停止時はローカル Qwen4 が自動で作業者として動きます。Pi を有効にする手順は [Pi でローカルモデルを使う](t3code.md#pi-でローカルモデルを使う) にあります。OpenCode の定義は、Pi への移行が終わるまで残しています。プロバイダ定義を変えた後は `systemctl --user restart t3code` で T3 Code に再読み込みさせます。

## やめる

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択から `local_llm(nixos-desktop)` を消して switch します。`/var/lib/polystrata` のモデルファイル（52 GB）は自動では消えないので、不要なら `sudo rm -rf /var/lib/polystrata` で削除します。

## 設計

### モデル本体を `/var/lib/polystrata` に置く

37.3 GB の GGUF を `fetchurl` で `/nix/store` へ入れると、モデル更新のたびに 74 GB 以上の空き容量が必要になり、ルートディスクを圧迫します。そのためバイナリ・Python 環境・起動スクリプトだけを Nix store で宣言的に固定し、モデル本体は `polystrata-fetch-models` が固定 URL と SHA-256 検証付きで `/var/lib/polystrata/models` に管理します。

### Gemma 4 を PolyStrata の 2 つ目のモデルにする

31B ではなく 26B-A4B を使います。31B は毎トークンで全部の重みを読む dense のモデルで、8 GB の VRAM に収まりません。RX 6600 では毎秒 4 トークン程度と見積もっていて、1 つの返信の間、数分にわたって GPU をふさぎます。26B-A4B は一部の重みだけを読む MoE なので、RAM と分けて置いても速く動きます。

### 要求ごとに GPU の順番を取る

`polystrata` は列の外で動き続けるサーバなので、GPU Queue からは計算しているかどうかが見えません。[gate.py](../../props/agents/polystrata/gate.py) が要求ごとにタスクを 1 つ始め、答え終わるまでタスクを終わらせないことで、ほかの計算と重ならないようにしています。サーバが動いている間ずっと順番を持たせると、要求がない間もほかの処理が始まりません。

タスクが途中で止められても、サーバの計算はすぐには止まりません。そこで、どのタスクも、始める前に `polystrata` が要求を処理していないことを確かめます。この確認が漏らさないように、[polystrata](../../props/agents/polystrata/default.nix) のパッチで、サーバが要求を数えてから本文を受け取るようにしています。モデルの切り替えも、順番が来た要求の中で始まるように書き換えています。PolyStrata を更新するときは、2 つのパッチが当たることと、`gpu-queue-agents` の check が通ることを確かめます。

### フォールバックをルーター層で吸収する

`pstack-t3` の `roles.json` の `backups` は usage limit エラー時かつ別プロバイダ間でのみ動作するため、Colab ランタイム切断や同一 OpenCode プロバイダ内での切替には使えません。`llm-fallback-router` で Colab → ローカル Qwen4 の優先順位を吸収することで、T3 Code を再起動せずに安全に切り替えられます。

### Colab のセッションを systemd のサービスにする

`colab-glimmer.service` は、公式の [Colab CLI](https://github.com/googlecolab/google-colab-cli) で GPU を借り、`glimmer-colab.py` を実行し、`colab ssh` で Colab のポートを `127.0.0.1:8083` へ転送します。サービスが動いている間だけ Colab があり、サービスが終わると GPU を返すので、URL や鍵を手で写すことも、推論サーバーをインターネットに出すこともありません。ルーターは、名指しされたときに `systemctl --user start` で準備完了まで待ちます。

ブラウザなら L4 を借りられることが多いのですが、CLI にブラウザを名乗らせて借りることはしません。アカウントを止められるおそれがあるためです。

### コンテキストを 65,536 に揃える

Colab では、L4 の VRAM に収まるように、Glimmer を `--ctx-size 65536` で動かします。クライアントにこれより大きい値を知らせると、クライアントは圧縮が要らないと判断して長すぎるプロンプトを送り、Colab は HTTP 400 を返します。400 はフォールバックの対象ではないので、クライアントが同じ要求を繰り返すとループになります。ローカルの PolyStrata は 131,072 まで受けますが、ルーターは要求ごとに送り先を選ぶので、小さい方に揃えます。

### ツール出力を到着順に置き換える

クライアントは毎回、置き換える前の履歴全体を送ります。届いた履歴の全体だけを見て下限まで置き換えると、会話が伸びるたびに新しく 1 件が置き換わり、バックエンドの KV キャッシュがそこから先で無効になります。ルーターは状態を持たずに、メッセージを到着順にたどり、合計が上限を超えた時点ごとに下限まで置き換えます。前の要求での置き換えは次の要求でも同じになるので、キャッシュは上限に達したときだけ無効になります。

ローカル Qwen4 のしきい値は Colab より低くしています。3 ビット量子化のモデルが長いプロンプトで指示を見失うのを避けるためです。

トークン数は UTF-8 のバイト数の 3 分の 1 で見積もります。英数字は 3 文字、日本語は 1 文字を 1 トークンと数えます。
