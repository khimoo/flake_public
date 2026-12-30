# Blender

nixos-desktop の Blender（ROCm 版）は、画質に関わる設定を変えずに、描画を Vulkan、Cycles を HIP の GPU で動かす。
起動中だけ GameMode で GPU の性能設定を固定し、CPU の標準の boost は常に許可する。

実装: [blender.home.nix](../../props/media/blender.home.nix) / [起動ラッパー](../../props/media/blender-gpu-defaults/blender.sh) / [Cycles の起動時スクリプト](../../props/media/blender-gpu-defaults/scripts/startup/cycles_hip_gpu.py) / [cpu_boost.nixos.nix](../../props/system/cpu_boost.nixos.nix)

## 有効にする条件

[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `game_development(<ホスト>, <ユーザー>)` を入れると `blender` が入る。
`blender` は ROCm で計算できるホストで選ぶ。`gamemode` も一緒に入る。
`cpu_boost` は nixos-desktop の選択で別に選ばれているので、Blender を外しても残る。

## 起動すると決まること

GUI（ランチャーやファイルのダブルクリック）でも、端末の `blender`（`-b` を含む）でも同じ起動ラッパーを通る。

| 対象 | 決まること |
|---|---|
| 描画の GPU バックエンド | `--gpu-backend vulkan` を付ける。引数に `--gpu-backend` があれば付けない。Vulkan を初期化できないと Blender が OpenGL で起動する |
| Cycles の計算デバイス | 最初にファイル（起動時のファイルを含む）を読んだとき、HIP の GPU だけを使い、CPU を外す。HIP の GPU が見つからなければ何も変えない |
| 各シーンの Cycles のデバイス | ファイルを読むたびに CPU のシーンを GPU にする。OSL かパスガイディングを使うシーンは CPU のまま残す |
| HIP RT、GPU での OIDN | Blender が対応を報告したときだけ有効にする。nixpkgs の `pkgsRocm.blender` 5.2.3 はどちらも非対応と報告するので、今は変わらない |
| GameMode | Blender の起動時に別プロセスで要求する。Blender が終了すると、クラッシュや強制終了の場合もこのプロセスが終了する |

レンダーエンジン、サンプル数、解像度などの画質の設定は変えない。
起動時スクリプトはユーザー設定（`userpref.blend`）を保存しない。ユーザーが設定を保存すると、そのときの HIP の選択も保存される。
シーンのデバイスの変更はファイルを未保存の状態にしない。保存すると GPU のまま保存される。

GameMode が要求中に変えるのは、[hosts/nixos-desktop/default.nix](../../hosts/nixos-desktop/default.nix) の `gamemode` の GPU の性能レベル（`high`）と CPU の governor（`performance`）。
音楽制作の `musnix` が governor を常に `performance` にしているので、nixos-desktop で GameMode が実際に変えるのは GPU だけになる。
要求中は、LLM など、ほかの GPU の処理を待たせる（[GPU の共用](local-llm.md#ゲームの間は-gpu-を空ける)）。

## 連続レンダーでデータを再利用する

ファイルを開いたときに Cycles で HIP を使うシーンでは、Persistent Data を有効にする。レンダー後もデータをメモリに残し、同じプロセスでの再レンダーやアニメーションの次のフレームで再利用する。EEVEE から手動で Cycles に切り替えたときは自動では変わらない。

メモリが不足する作品では、`BLENDER_PERSISTENT_DATA=0 blender scene.blend` で起動すると、HIP を使ったまま読み込み時に保持を無効にできる。起動後はレンダープロパティの「パフォーマンス」でも変更できる。作品を保存するとこの設定も保存される。次に開くときは再び起動時の設定が優先される。

## OpenGL で起動する

- GUI: [スタートメニュー](niri.md#ハブ)で `opengl` を検索し、Blender の「OpenGL で開く」を選ぶ
- 端末: `blender --gpu-backend opengl ファイル.blend`

## 動作を確かめる

```sh
# CPU の boost が許可されているか（1 なら許可）
cat /sys/devices/system/cpu/cpufreq/boost
systemctl status cpu-boost.service

# Blender の起動中に GameMode が有効か
gamemoded -s

# GPU の性能レベル（Blender の起動中は high、終了すると auto）
cat /sys/bus/pci/devices/0000:43:00.0/power_dpm_force_performance_level

# 使われる GPU バックエンド、計算デバイス、シーンのデバイス
blender -b ファイル.blend --python-expr 'import bpy; p = bpy.context.preferences.addons["cycles"].preferences; print(p.compute_device_type, [(d.name, d.use) for d in p.devices], bpy.context.scene.cycles.device)'
```

`cpu-boost.service` が失敗していれば、BIOS が boost を固定している可能性がある。BIOS の Core Performance Boost の設定を確かめる。

## 性能を測る

```sh
python3 props/media/blender-bench.py                    # PATH の blender で 4 通りを測る
python3 props/media/blender-bench.py --blender /nix/store/...-blender-5.2.3/bin/blender --repeat 5
```

[blender-bench.py](../../props/media/blender-bench.py) は同じ生成シーンを、Cycles の CPU と HIP、EEVEE の Vulkan と OpenGL で描画し、1 回目を除いた時間を JSON で出す。
空の HOME と `--factory-startup` で動かすので、ユーザー設定と起動時スクリプトは結果に影響しない。
`--blender` に起動ラッパーを渡すと GameMode が有効になり、実機の GPU の性能レベルが変わる。

## 設計

### Vulkan を既定にし、引数で OpenGL に戻せるようにする

GPU バックエンドは起動後に変えられないので、起動ラッパーが引数で選ぶ。
Blender 5.2.3 の工場出荷時の既定は OpenGL で、ユーザー設定の値が明示的な選択か既定かは区別できない。そのためユーザーが OpenGL に戻す手段は、引数の `--gpu-backend` とデスクトップエントリのアクションにした。
Vulkan のインスタンスを作れないとき、Blender 5.2.3 は同じプロセスで OpenGL に切り替えて起動を続ける（ICD を無効にして確認した）。起動ラッパーは失敗を判定しない。

nixos-desktop（RX 6600、Mesa 26.3.1）で、`-b` の EEVEE の描画は Vulkan のほうが時間のばらつきが大きかった。同じ条件で OpenGL は 4.3〜4.5 秒に収まり、Vulkan は 3.7 秒の回も 70 秒の回もあった。端末からの描画が遅いときは、まず `--gpu-backend opengl` で比べる。

### Cycles の設定は起動時スクリプトで変える

Cycles の計算デバイスはアドオンの設定、シーンのデバイスはファイルのデータなので、引数では選べない。
起動ラッパーが `BLENDER_SYSTEM_SCRIPTS` の先頭にスクリプトの場所を足し、`startup` のスクリプトがファイルの読み込み後（`load_post`）に設定する。ユーザーの `BLENDER_SYSTEM_SCRIPTS` は後ろに残る（Blender 5.2.3 は `:` 区切りの複数の場所を読む）。
`userpref.blend` を Nix で配る形は退けた。ユーザーが Blender の中で変えた設定を上書きし、Blender が書き込めない。

計算デバイスを変えるのはセッションの最初の 1 回だけにした。セッション中にユーザーが CPU を戻したり GPU を外したりした選択を、次のファイルを開いたときに上書きしないため。

OSL とパスガイディングは Cycles が CPU でしか実行しない（Cycles の UI もパスガイディングの設定を CPU のときだけ表示する）。GPU にすると同じサンプル数でも結果が変わるので、これらのシーンは CPU のまま残す。

HIP RT と GPU での OIDN は、`_cycles.get_device_types()` の 6 番目の値と、HIP のデバイスの OIDN の対応（Cycles のアドオンの `has_oidn_gpu_devices()`）で判定する。nixpkgs の ROCm 版 5.2.3 はどちらも偽を返す。独自にビルドしたものには切り替えない。

### GameMode は Blender とは別のプロセスで要求する

GameMode 1.8.2 は要求したプロセスに `pin_cores` を適用する。nixos-desktop の `pin_cores`（ゲームのための NUMA ノード 0 のコア）を Blender に適用すると、Cycles の CPU 描画のスレッドが半分のコアに押し込まれる。
そこで起動ラッパーが `gamemoded -r` を子プロセスとして起動し、それが要求する。固定と renice の対象はこの子プロセスで、Blender は全コアを使える。
起動ラッパーは自身の PID を子に渡し、同じ PID のまま Blender に置き換わる。子は `setpriv --pdeathsig KILL` の設定後、新しい Bash で親 PID を照合する。設定前に親が終了していれば `gamemoded -r` を起動しない。
設定後に親が終了すると、子は起動途中でも SIGKILL で終了する。SIGINT は起動途中に無視されることがあるため使わない。
要求済みの場合、子が明示的に要求を解除するのではなく、GameMode 1.8.2 のデーモンが定期チェックで子の消滅を検出して解除する（`daemon/gamemode-context.c`）。元の設定に戻るのは他の要求もなくなった後で、Blender の終了と同時とは限らない。
D-Bus や GameMode がなければ要求は失敗し、Blender はそのまま起動する。

### CPU の boost は独立した利用目的で許可する

nixos-desktop（Ryzen Threadripper 1950X、`acpi-cpufreq`）は起動時に `/sys/devices/system/cpu/cpufreq/boost` が 0 だった。boost は Blender を使うときに限らず常に許可するとユーザーが決めたので、`blender` の右辺には入れず、`cpu_boost` を単独で選ぶ。
`cpu_boost` は起動時に 1 を書くだけで、governor や電力の上限は変えない。
