# PLaMo Translate

コピーした文章や画像を、手元の PLaMo 3 Translate で訳します。英語から日本語にも、日本語から英語にも訳せます。画像の中の文字も読みます。

- `plamo-paste`: 貼り付けたものを訳すウィンドウ
- `plamo_translate`: ほかのプログラムから使う、翻訳の Python ライブラリ

## 貼り付けて訳す

1. `plamo-paste` を起動すると、空のウィンドウが開きます。開いたまま使い続けられます。
2. 文章か画像をコピーして、ウィンドウで `Ctrl+V` を押します。画面の一部を訳すときは、スクリーンショットをコピーします。
3. 次に貼り付けると、前の内容と入れ替わります。前の翻訳が途中なら、そこでやめます。

ボタンは、ポインタをウィンドウに置くと出ます。

- 「英→日」を押すと「日→英」に替わり、今の内容も訳し直します。
- 「原文」か `Space` を押している間は、原文に戻ります。

文章の訳は、選んで `Ctrl+C` でコピーできます。

手書きの小さい文字は、読み間違えることがあります。画像の縦書きの文字は訳しません。

ウィンドウの app-id は `plamo-paste` です。Wayland で使います。

## 前提

llama.cpp の `llama-server` を2つ使います。モデル名は `plamo-3-translate` です。次のタスク名とポートは例で、[入れる](#入れる)ときに引数で渡します。

- GPU のサーバは `127.0.0.1:18080` です。[GPU Queue](../gpu-queue/README.md) のタスク `plamo-8b` として宣言します。1 回の翻訳のたびに `gpu-queue try plamo-8b` で動かし、訳し終わると止めます。
- CPU のサーバは `127.0.0.1:18081` です。タスクをすぐに始められないとき、またはサーバが 30 秒以内に起動しないときに使います。常に動かしておきます。

タスク `plamo-8b` のコマンドは、次のように動くものにします。

- 始まったら、標準出力に `started` の 1 行だけを出します。サーバの出力は標準出力に混ぜません。
- 標準入力が閉じるまで、サーバを動かします。
- 終わるときと、SIGTERM を受け取ったときは、サーバを残しません。

```sh
#!/usr/bin/env bash
exec 3<&0
llama-server -m plamo-3-translate-8b-Q4_K_M.gguf -c 8192 -np 1 \
  --host 127.0.0.1 --port 18080 --alias plamo-3-translate --jinja --no-prefill-assistant </dev/null >&2 &
cat <&3 >/dev/null &
trap 'kill -KILL $(jobs -p) 2>/dev/null; wait' EXIT
trap 'exit 143' TERM
echo started
wait -n
```

CPU のサーバは次のように動かします。

```sh
llama-server -m plamo-3-translate-2b-Q4_K_M.gguf -c 8192 -np 1 --device none \
  --sleep-idle-seconds 300 \
  --host 127.0.0.1 --port 18081 --alias plamo-3-translate --jinja --no-prefill-assistant
```

## 入れる

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. {
  gpu-queue = callPackage /path/to/gpu-queue { };
  gpuTask = "plamo-8b";
  gpuPort = 18080;
  cpuPort = 18081;
}'
```

`/path/to/gpu-queue` は [GPU Queue](../gpu-queue/README.md) のディレクトリです。タスク名とポートは、動かすサーバに合わせます。合わないと、翻訳は CPU のサーバに回るか、原文のまま表示されます。ビルドはテストも実行します。`result/bin/plamo-paste` を起動します。

## ライブラリとして使う

パッケージの `library` 出力の `lib` を `PYTHONPATH` に入れます。この出力は、ウィンドウと文字の読み取りのプログラムを含みません。

```python
import time
from plamo_translate.queue_client import translation_lease
from plamo_translate.translate import Translator

with translation_lease() as server:
    translator = Translator(server, deadline=time.monotonic() + 180, target="ja")
    print(translator.markdown("Run `nix build` first."))
```

- `translation_lease()` は、GPU か CPU のサーバを選びます。CPU を選ぶと `server.on_cpu` が真になります。どちらも使えなければ `TranslationError` になります。
- `markdown()` は、コードと URL、もう訳す先の言語で書かれた文章を変えません。訳せなかった部分は原文のまま返し、その数を `translator.failures` に足します。
- 会話を訳すときは、`said` に直前までの発言、`pairs` にそれまでの原文と訳を渡すと、訳語がそろいます。

PLaMo に渡す会話の長さは、メモリではなく読み込みの待ち時間で決めています。量は [queue_client.py](plamo_translate/queue_client.py) の `_GPU_CONTEXT_TOKENS` と `_CPU_CONTEXT_TOKENS` で変えます。

## テスト

Python 3.11 以上で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
