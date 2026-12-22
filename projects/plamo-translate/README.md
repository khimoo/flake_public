# PLaMo Translate

Hermes Agent のプラグインです。Claude と OpenAI のモデルが英語で書いた返信を、手元の PLaMo 3 Translate で自然な日本語に訳します。Gemini などほかのモデルの返信は訳しません。

- 対象のモデルには、英語で返信するよう新しいセッションで指示します。
- 訳した返信は、次の依頼で英語の原文に戻してからモデルへ送ります。会話が日本語へ流れるのを防ぎます。
- `clarify` ツールの質問と選択肢も訳します。
- Hermes の記憶とスキルの見直しのターンは訳しません。
- 英語の返信をすぐ表示し、訳し終わったら日本語に置き換えます。訳せなかったときは、英語のまま注記を付けます。

## 前提

llama.cpp の `llama-server` 互換のサーバを使います。モデル名は `plamo-3-translate` です。

- GPU のサーバは `127.0.0.1:18080` です。GPU Queue のデーモンに渡します。プラグインは訳す前に、`$XDG_RUNTIME_DIR/gpu-queue.sock` からこのサーバを借ります。
- CPU のサーバは `127.0.0.1:18081` です。GPU のサーバを `gpu_wait_seconds`（既定は 5 秒）以内に借りられないとき、または借りたサーバが起動しないときに使います。常に動かしておきます。

`llama-server` を使う例です。CPU では、小さい 2B のモデルを使います。

```sh
gpu-queue daemon llama-server -m plamo-3-translate-8b-Q4_K_M.gguf -c 2048 -np 1 \
  --host 127.0.0.1 --port 18080 --alias plamo-3-translate --jinja --no-prefill-assistant
llama-server -m plamo-3-translate-2b-Q4_K_M.gguf -c 2048 -np 1 --device none \
  --sleep-idle-seconds 300 \
  --host 127.0.0.1 --port 18081 --alias plamo-3-translate --jinja --no-prefill-assistant
```

## 入れる

[plamo_translate](plamo_translate/) ディレクトリを Hermes のプラグインとして置き、Hermes の設定で有効にします。

```sh
ln -s "$PWD/plamo_translate" ~/.hermes/plugins/plamo-translate
python3 plamo_translate/configure.py ~/.hermes/config.yaml
```

`configure.py` は `plugins.enabled` に `plamo-translate` を足し、`plugins.disabled` から外し、`plugins.hook_callback_timeout` を 0 にします。設定ファイルのほかの値とコメントは残します。ruamel.yaml が要ります。

訳し方は、プラグインのディレクトリに置く `config.yaml` で変えられます。キーは `form`、`glossary`、`ctx_size`、`request_timeout_seconds`、`cpu_request_timeout_seconds`、`gpu_wait_seconds`、`startup_timeout_seconds`、`max_chunk_chars` です。既定値は [\_\_init\_\_.py](plamo_translate/__init__.py) の `load_config` にあります。

## ビルド

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. { }'
```

`result` がプラグインのディレクトリになります。テストは入りません。ビルドはテストも実行します。

## テスト

Python 3.11 以上、PyYAML、ruamel.yaml で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
