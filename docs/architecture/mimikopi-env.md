# mimikopi-env の設計

使い方: [mimikopi-env](../howtouse/cli-tools/mimikopi-env.md)
実装: [props/media/mimikopi-env](../../props/media/mimikopi-env/default.nix)、[mimikopi.home.nix](../../props/media/mimikopi.home.nix)

## 使いみち

耳コピ（楽曲の自動採譜）のスキルは、音源分離と採譜の ML モデル（basic-pitch、Transkun、YourMT3+ など）を、モデルごとに分けた uv の環境で動かす。
モデルによって PyTorch と TensorFlow のどちらを使うか、どの版を要求するかが違うので、一つの環境には同居させられない。
どのモデルも PyPI の manylinux wheel で入るため、NixOS では FHS 環境の中でしか動かない。

## 確かめた結果

2026-10-18 に nixos-desktop で確かめた。

- GPU は PCI ID `1002:73ff`（Navi 23 世代、RX 6600 系、gfx1032）。`/dev/kfd` と `/dev/dri/renderD128` は誰でも読み書きできる。
- Nix の Python 3.11.16 で作った uv の venv に torch 2.14.1+cpu を入れると、`import torch` が `ImportError: libstdc++.so.6: cannot open shared object file` で失敗した。Nix の `stdenv.cc.cc.lib` と `zlib` を `LD_LIBRARY_PATH` に入れると動いた。
- torch 2.9.1+rocm6.4 は、上の二つに加えて `zstd`、`libdrm`、`numactl`、`elfutils`、`xz`、`bzip2` を `LD_LIBRARY_PATH` に入れると import できた。
- `HSA_OVERRIDE_GFX_VERSION=10.3.0` を付けると、GPU で 4096 次の行列積 10 回が 0.39 秒で終わり、Conv1d も通った。付けないと HIP のカーネルエラーで失敗した。
- torch 2.9.1+rocm6.4 の環境は展開後に約 15GB あり、ルートの空き（約 18GB）が 119MB まで減った。
- `HSA_OVERRIDE_GFX_VERSION=10.3.0` は、torch 2.11.0+rocm7.1 でも通った（行列積、Conv1d、STFT が CPU の結果と一致した。2026-12-31）。
- `mimikopi-env` の中では、`LD_LIBRARY_PATH` を使わずに、uv が取得した Python 3.11 の torch 2.9.1+rocm6.4 で同じ行列積と Conv1d が GPU で通った。
- uv のキャッシュは `du` で 15GB だったが、sda1 の使用量は約 5GB しか増えなかった。`compress=zstd` で ROCm のライブラリが縮むためと考えられる。

## buildFHSEnv で動かす

[props/media/mimikopi-env](../../props/media/mimikopi-env/default.nix) は buildFHSEnv で、ROCm 版の torch が読むライブラリと `ffmpeg` を FHS の配置に並べる。
nix-ld をこのホストで有効にする案は退けた。uv が取得する Python に限らず、ダウンロードしたビルド済みのバイナリがホスト全体で動くようになり、Nix の管理外のものが入り込んでも起動の失敗で気づけなくなる。
会社 PC では nix-ld を有効にしている（[wsl.md](./wsl.md#uv-が取得する-python-を-nix-ld-で動かす)）。

環境の中では、uv のキャッシュ（`UV_CACHE_DIR`）、uv が取得する Python（`UV_PYTHON_INSTALL_DIR`）、Hugging Face と PyTorch のチェックポイント（`HF_HOME`、`TORCH_HOME`）をデータディレクトリに向ける。
uv はキャッシュから環境へハードリンクで展開するので、キャッシュと環境を同じファイルシステムに置くと、同じ版の torch を複数のモデルの環境で共有できる。
スキルがモデルの環境を置く場所は `MIMIKOPI_DATA_DIR` で渡す。

`HSA_OVERRIDE_GFX_VERSION` は GPU で決まる値なので、パッケージの引数にして [hosts/facts.dsl](../../hosts/facts.dsl) の `mimikopi_hsa_override` から渡す。
PyTorch の ROCm 版の wheel には gfx1032 向けのカーネルが入っていないので、`10.3.0` を指定して gfx1030 として扱わせる。
GPU（ROCm）が要るので、[shell.home.nix](../../props/development/shell.home.nix) ではなく利用目的 `make_music` の右辺で `mimikopi` を入れる。GPU の有無は評価では確かめないので、`make_music` は ROCm で計算できるホスト（今はデスクトップ）でだけ選ぶ。

## GPU を使うコマンドだけを列に並べる

`mimikopi-gpu` は、同じ環境を [GPU Queue](../../projects/gpu-queue/README.md) のタスクとして実行する。コマンドが GPU を使うかどうかは中身を実行するまで分からないので、呼び出す側が入口を選ぶ。
入口を間違えても GPU の計算が列の外で動かないように、`mimikopi-env` は `HIP_VISIBLE_DEVICES=-1` で torch から GPU を隠す（torch 2.9.1+rocm6.4 で `torch.cuda.is_available()` が `False` になる）。

## 音源分離に Stem Fission を使う

[stem-fission](../../props/media/stem-fission/default.nix) は、Meta の [Stem Fission](https://github.com/facebookresearch/stem-fission) の `v1-Large` を動かす。
環境の中のコマンド `stem-fission-core` が計算を受け持ち、利用者が呼ぶ `stem-fission` と、耳コピのスキルの分離のアダプタの両方が使う。
アダプタは GPU のタスクの中で動くので、列に並び直す `stem-fission` は呼べない。

上流のコードと配布物は、`68b464e` の時点では RX 6600 でそのまま動かない。次の 4 点で合わせている。

- **attention を分けて計算する。** PyTorch の ROCm 版は、省メモリの attention（AOTriton）を gfx1030 向けに持たない（2.14.1 と 2.16.0 の `aotriton.cmake` で確認）。代わりに使われる計算は、テンソルの形から求めると最大で約 17 GiB 要る。
- **周波数の層と畳み込みをフレームで分ける。** ROCm 6.4 の MIOpen は、最も大きい畳み込みで 2.64 GiB の作業領域を確保しようとして失敗した。
- **bfloat16 ではなく float16 で計算する。** gfx1030 は bfloat16 を直接計算できない。float16 は約 2.2 倍速く、出力の差は 54 dB だった。重みも float16 に変えて、半分の大きさで置く。
- **torch は 2.9.1+rocm6.4 を使う。** 上流は 2.11 以降を求めるが、使う範囲は 2.9.1 で動く。2.11.0+rocm7.1 との出力の差は 66 dB 以上で、速さも同じだった。ほかのモデルと版をそろえると、uv のキャッシュを共有できる。

分ける計算はどれも独立していて、式は変わらない。上流の版を上げるときは、同じ曲を前の版と新しい版で分けて比べる。

CPU では動かさない。8 秒の区切り 1 つに、小さい `v1-Small` でも約 80 秒かかり、`v1-Large` はその約 40 倍かかる（README の値）。

重みは読み込みのたびに全部読むので、`@mimikopi` ではなく、空きのあるルートの `~/.local/share/stem-fission` に置く。

## データを SATA の専用 subvol に置く

ルートの空き約 18GB に対して、ROCm 版の torch だけで約 15GB を使う。
[mimikopi.home.nix](../../props/media/mimikopi.home.nix) が、ユーザーのホームの `~/.local/share/mimikopi` をパッケージに渡す。OS のマウント先も [mimikopi.home.nix](../../props/media/mimikopi.home.nix) が同じパスと、事実の `mimikopi_data_subvolume` から作る。

SATA SSD に `@mimikopi` を作り、`~/.local/share/mimikopi` にマウントする（[mimikopi.home.nix](../../props/media/mimikopi.home.nix)）。mimikopi が入らないホストではマウントも作らない。
モデルの読み込みはシーケンシャル読みが中心で、[disk-tiering.md](./disk-tiering.md) の分け方ではコールド層に当たる。

`/mnt/backup` の下にディレクトリを作る案もあった。`systemd.tmpfiles` に一行足すだけで済むが、再取得できる数十 GB をバックアップの退避先に混ぜることになるので退けた。

subvol は手で作るので、作る前に switch や再起動をすると、マウントの失敗で起動が止まる。
これを避けるためにマウントに `nofail` を付けている。
ただし `nofail` だと、マウントに失敗してもマウント先のディレクトリはルート側に残り、そこへ書き込めてしまう。
検証中にルートを埋めかけたので、`mimikopi-env` は起動時に `mountpoint -q` でデータディレクトリを確かめ、マウントされていなければ止まる。
[tests/default.nix](../../tests/default.nix) は `nofail` が付いていることを確かめる。

## 代償

モデルの環境の Python を実行するものは、`mimikopi-env` の中で起動する必要がある。
`@mimikopi` がマウントされていない間は、`mimikopi-env` は何も実行せずに止まる。

## 未確定

- `/opt/amdgpu/share/libdrm/amdgpu.ids` が見つからないという警告が出るが、GPU の名前が汎用の「AMD Radeon Graphics」になるだけで、計算には影響しなかった。
