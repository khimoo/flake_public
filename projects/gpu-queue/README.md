# GPU Queue

GPU を使う処理を、ユーザーごとに一つずつ受け付け順に実行します。ゲームや Blender が GPU を使っている間はジョブを始めず、動いているジョブも止めます。翻訳サーバのような常駐プロセスは、ジョブと交代で起動します。

Linux 専用です。`prctl` と `/proc` を使います。

## 使い方

ユーザーごとにデーモンを一つ起動します。コマンドを渡すと、そのコマンドを貸し出し用のサーバとして使います。

```sh
gpu-queue daemon [SERVER_COMMAND [ARGS...]]
```

ジョブはクライアントから送ります。デーモンは、クライアントの標準入出力、作業ディレクトリ、環境変数でジョブを実行し、ジョブの終了コードをクライアントの終了コードにします。

```sh
gpu-queue run COMMAND [ARGS...]
gpu-queue batch COMMAND [ARGS...]
```

- `run` のジョブは、優先するアプリが GPU を使い始めると止まり、143 で終わります。
- `batch` のジョブは、優先するアプリが終わるのを待って最初からやり直します。
- 30 分を超えたジョブは止まり、124 で終わります。シグナルで終わったジョブは 128 にシグナル番号を足した値で終わります。
- クライアントが先に終了すると、デーモンはそのジョブを止めます。

デーモンとクライアントは `$XDG_RUNTIME_DIR/gpu-queue.sock` でつながります。

### 優先するアプリ

次のプロセスが動いている間は、ジョブを始めません。`gamemoded -s` が `gamemode is active` を返す間も同じです。判定は [foreground.py](foreground.py) にあります。

- Blender
- Steam のゲーム（`reaper SteamLaunch AppId=<番号> -- <ゲーム>`）と Proton のゲーム
- Prism Launcher の Minecraft

### サーバの貸し出し

クライアントがソケットに `plamo\n` を送ると、デーモンは `SERVER_COMMAND` を起動して `ready\n` を返します。クライアントは使い終わったら `done\n` を送ります。

- 貸し出しも、ジョブと同じ列に並びます。
- `done\n` の後もサーバを 45 秒残し、次の貸し出しに使います。ジョブが来たとき、または優先するアプリが動き始めたときは、すぐ止めます。
- `done\n` を送らずに接続が切れたとき、または 15 分を超えたときは、サーバを止めます。

クライアントの例は PLaMo Translate の `queue_client.py` です。

## ビルド

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. { }'
```

`result/bin/gpu-queue` ができます。ビルドはテストも実行します。Nix を使わない場合は、`python3 gpu_queue.py daemon` のようにスクリプトを直接実行します。

## テスト

Python 3.11 以上で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
