# GPU Queue（作り直し版）

登録した GPU のタスクを、呼び出した順に一つずつ実行します。先頭のタスクは、必要な VRAM が空いてから始まります。空きが足りないときは、GPU を使い続ける常駐サーバに、VRAM を空けるよう頼みます。常駐プロセスはありません。

Linux 専用です。cgroup v2、systemd のユーザーマネージャ、amdgpu ドライバを使います。一人のユーザーが使う一つの GPU を対象にします。

[今の GPU Queue](../gpu-queue/README.md) とは列も宣言も別です。どちらもコマンド名が `gpu-queue` なので、同じユーザーの環境に両方は入れられません。

## 使い方

```sh
gpu-queue run NAME [ARGS...]   # 順番と VRAM を待って、タスク NAME を実行する
gpu-queue try NAME [ARGS...]   # 今すぐ始められるときだけ実行する。始められなければ 75 で終わる
gpu-queue status               # 空き VRAM と、列にある呼び出しの番号、タスク名、状態
gpu-queue cancel NUMBER        # その番号の呼び出しを、子孫のプロセスも含めて止める
gpu-queue check                # 宣言と、宣言したプログラムが実行できることを確かめる
```

`ARGS` は、宣言したコマンドの後ろにそのまま付きます。タスクは呼び出したプロセスを置き換えて動くので、PID、標準入出力、作業ディレクトリ、環境変数、終了コード、シグナルは、直接実行したときと同じです。

- 待っている理由は、標準エラー出力と `status` に出ます。`status` に引数は出ません。
- 待ち時間にもタスクの実行時間にも、上限はありません。
- `try` は、列に誰かいるときは待たずに 75 で終わります。列が空でも、ほかの呼び出しが列に並ぶ瞬間などに重なると 75 で終わります。やり直すことも、常駐サーバに VRAM を空けるよう頼むこともありません。
- 始めずに終わるほかの場合（未登録の名前や宣言の誤りなど）は 125 で終わります。`cancel` で止めた呼び出しは、SIGTERM か 125 で終わります。scope を作れないときは、`systemd-run` の終了コード（1）になります。タスク自身が同じ値で終わったときは、終了コードだけでは区別できません。

## 宣言

宣言は `$XDG_CONFIG_HOME/gpu-queue/config.json`（既定は `~/.config`）から読みます。`gpu-queue --config FILE ...` で別のファイルを読めます。

```json
{
  "device": "/sys/bus/pci/devices/0000:03:00.0",
  "tasks": {
    "transcribe": { "command": ["/opt/bin/transcribe"], "requiredVramMiB": 4000 },
    "ask": { "command": ["/opt/bin/ask"], "requiredVramMiB": ["/opt/bin/ask-vram"], "provider": "llm" }
  },
  "providers": {
    "llm": { "release": ["/opt/bin/llm-unload"] }
  }
}
```

| 項目 | 内容 |
|---|---|
| `device` | GPU の sysfs のディレクトリ。`mem_info_vram_total` と `mem_info_vram_used` を読む |
| `command` | タスクのコマンド。先頭はプログラムの絶対パス |
| `requiredVramMiB` | 始めるときに空いている必要がある VRAM。0 以上の整数か、その整数を1行で出力するコマンド。出力は改行を含めて 64 バイトまで |
| `provider` | タスクが使う常駐サーバ。省略できる。このタスクのために、このサーバの `release` は実行しない |
| `release` | 常駐サーバに VRAM を空けさせるコマンド |

flake_public では、利用目的 `gpu_queue_next` を選んだユーザーの Home Manager の設定に、同じ形で `local.gpuQueue` を書きます。JSON はそこから作られ、ビルド時に `gpu-queue check` が確かめます。

```nix
local.gpuQueue = {
  device = "/sys/bus/pci/devices/0000:03:00.0";
  tasks.transcribe = {
    command = [ (lib.getExe transcribe) ];
    requiredVramMiB = 4000;
  };
  providers.llm.release = [ (lib.getExe llm-unload) ];
};
```

宣言は呼び出しごとに一度だけ読みます。待っている間に宣言を変えても、その呼び出しには影響しません。列は宣言の版が違っても共通です。

## 順番と VRAM

呼び出しは、それぞれ専用の systemd の scope（`gpu-queue-<UUID>.scope`）に入ってから、列の最後に並びます。scope にプロセスが一つでも残っている間は、次のタスクを始めません。呼び出したプロセスが先に終わっても同じです。scope の状態を読めないときも始めません。

先頭の呼び出しは、必要な量と空き VRAM を比べます。

- 足りれば、タスクを一度だけ実行します。
- 足りなければ、ほかの常駐サーバの `release` を一つ実行し、間隔を空けて（1 秒から最大 10 秒）測り直します。まだ足りなければ、名前の順で次のサーバに頼みます。
- 必要な量を求めるコマンドが失敗したときと、VRAM を読めないときは、`release` を実行せずに待って、やり直します。
- 必要な量を求めるコマンドの出力が整数でないときや 64 バイトを超えるとき、必要な量が GPU の全容量を超えるときは、待たずに 125 で終わります。`release` も実行しません。

必要な量を求めるコマンドは 10 秒、`release` は 60 秒で打ち切ります。どちらも終わった時点で、残した子孫のプロセスを止めます。標準出力は呼び出し元に出しません。

## タスクと常駐サーバが守ること

GPU Queue が見ているのは、scope のプロセスと、始める直前の空き VRAM だけです。次のことは、タスクと常駐サーバの側で守ります。

- **GPU の計算を scope の外に残さない。** 常駐サーバに計算を頼むタスクは、計算が終わるまで終わらないようにします。タスクが途中で止められて接続が切れたとき、サーバは計算をやめるか、計算が終わるまで `release` を失敗させて VRAM を持ち続けます。`systemd-run` や D-Bus で scope の外に起動したプロセスも、タスクが終わりを待ちます。
- **同じ列を中で待たない。** タスク、必要な量を求めるコマンド、`release` から `run` と `try` を呼ぶと、125 で断ります。常駐サーバが要求の処理中に列に並ぶ場合は検出できず、互いに待ち続けます。
- **`release` は何度実行してもよいものにする。** 同じサーバに繰り返し頼むことがあります。すでに空いていれば成功させ、ほかの要求を処理している間は中断せずに失敗させます。VRAM が実際に空いてから終わらせます。

GPU Queue を通さないプログラムは、タスクが始まった後でも VRAM を使えます。`requiredVramMiB` は始める条件で、確保や上限ではありません。

サービスから呼び出すと、タスクはサービスの cgroup の外で動きます。サービスを止めてもタスクが残ることがあるので、`gpu-queue cancel` で止めます。

## ビルドとテスト

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. { }'
```

ビルドは、宣言と VRAM の判定のテストも実行します。列のテストは、実行した人の systemd のユーザーマネージャと、偽の GPU を使います。実際の列と GPU には触れません。

```sh
GPU_QUEUE=$PWD/result/bin/gpu-queue python3 tests/test_gpu_queue.py
```
