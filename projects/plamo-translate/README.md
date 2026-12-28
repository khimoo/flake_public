# PLaMo Translate

Claude Code のフックです。Claude に英語で書かせ、手元の PLaMo 3 Translate で訳した日本語を表示します。ターミナル、T3 Code、Hermes Agent の、すべてのセッションで働きます。

- Claude の返信、`AskUserQuestion` の質問と選択肢、T3 Code の `send_to_user` の文章を訳します。
- 返信は表示だけを変えます。Claude が読む会話の記録は英語のままです。質問への答えは、日本語で Claude に届きます。
- コード、URL、日本語の文章はそのまま表示します。訳せなかった部分は英語のまま表示します。
- 訳語をそろえるため、あなたの発言と、それまでの英文と訳を PLaMo に渡します。どれもフックが `$XDG_RUNTIME_DIR/plamo-translate/` に記録するので、ログアウトすると消えます。

次のものは訳しません。

- ファイル、コミットメッセージ、ほかのツールに渡す文章
- サブエージェントの報告
- `claude -p` の出力

T3 Code の委任スレッドは普通のスレッドと区別できないので、委任元に届く報告も訳文になります。

そのセッションだけやめるときは、日本語で書くよう Claude に頼みます。

## 前提

llama.cpp の `llama-server` を2つ使います。モデル名は `plamo-3-translate` です。次のタスク名とポートは例で、[入れる](#入れる)ときに引数で渡します。

- GPU のサーバは `127.0.0.1:18080` です。[GPU Queue](../gpu-queue/README.md) のタスク `plamo-8b` として宣言します。フックは 1 回の翻訳のたびに `gpu-queue try plamo-8b` で動かし、訳し終わると止めます。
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

PLaMo に渡す会話の長さは、メモリではなく読み込みの待ち時間で決めています。量は [queue_client.py](plamo_translate/queue_client.py) の `_GPU_CONTEXT_TOKENS` と `_CPU_CONTEXT_TOKENS` で変えます。

## 入れる

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. {
  gpu-queue = callPackage /path/to/gpu-queue { };
  gpuTask = "plamo-8b";
  gpuPort = 18080;
  cpuPort = 18081;
}'
```

`/path/to/gpu-queue` は [GPU Queue](../gpu-queue/README.md) のディレクトリです。タスク名とポートは、動かすサーバに合わせます。合わないと、翻訳は CPU のサーバに回るか、英語のまま表示されます。ビルドはテストも実行します。`result/bin/plamo-translate-hook` を `PATH` の通った場所に置き、`~/.claude/settings.json` に登録します。

```json
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "plamo-translate-hook"
          }
        ]
      }
    ],
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "plamo-translate-hook"
          }
        ]
      }
    ],
    "MessageDisplay": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "plamo-translate-hook",
            "timeout": 300
          }
        ]
      }
    ],
    "PreToolUse": [
      {
        "matcher": "AskUserQuestion|mcp__t3-code__send_to_user",
        "hooks": [
          {
            "type": "command",
            "command": "plamo-translate-hook",
            "timeout": 300
          }
        ]
      }
    ]
  }
}
```

## テスト

Python 3.11 以上で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
