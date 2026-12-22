# マイクへのスピーカー音の回り込みを抑える（エコーキャンセル）

nixos-desktop および nixos-spin713 の PipeWire に、WebRTC ベースのエコーキャンセル（AEC）を設定している。desktop は既定のスピーカー出力を参照し、spin713 は仮想スピーカー `Echo-Cancel Sink`（node.name は `echo-cancel-sink`）に出力された音声を参照して、その回り込みをマイク入力から取り除く。
処理後の仮想マイクは `Echo-Cancel Microphone`（node.name は `echo-cancel-source`）となり、AEC に入力する実マイクはホストごとの `hosts/<ホスト>/default.nix` の `echo_cancel_source` で指定する（desktop は HyperX SoloCast、spin713 は内蔵マイクの `alsa_input.platform-avs_dmic.19.auto.stereo-fallback`）。

設計: [WebRTC エコーキャンセルの設計](../architecture/audio-echo-cancel.md)
実装: [call_audio.nixos.nix](../../props/hardware/call_audio.nixos.nix) / [call_audio_virtual_sink.nixos.nix](../../props/hardware/call_audio_virtual_sink.nixos.nix)

## 使い方

1. 設定適用後、一度ログアウトして再ログインする。すぐに反映させたい場合は、通話や録音を終了してから `systemctl --user restart pipewire pipewire-pulse wireplumber` を実行する（一時的に音声が途切れる）。
2. 通話・録音アプリでデバイスを選択する。
   - **nixos-desktop**: 入力に `Echo-Cancel Microphone` を、出力に通常のスピーカーを選択する。
   - **nixos-spin713**: 入力に `Echo-Cancel Microphone` を、出力に `Echo-Cancel Sink` を選択する。

デフォルトの入力・出力デバイスは実マイクと実スピーカーのままになっている。spin713 では仮想スピーカー方式（`monitor.mode = false`）にしているため、普段の動画・音楽再生中はマイクもエコーキャンセルも動作しない（その代わり、通常のスピーカーへ直接出力している別アプリの音声はエコー除去の参照に含まれない）。実マイクと通常のスピーカーに戻せば処理はバイパスされる。
アプリ自体にエコーキャンセル機能がある場合は、まずアプリ側をオフにして PipeWire の処理のみで音質を比較する。
ノイズ除去や自動ゲイン調整（AGC）はオフに設定している。音楽制作など、音声を加工したくない用途では実マイクを直接指定する。

## 動作確認

`wpctl status -n` を実行し、desktop では `echo-cancel-source` が、spin713 では `echo-cancel-source` と `echo-cancel-sink` が存在することを確認する。
`pwvucontrol`（「全ストリーム」表示に切り替え）または `qpwgraph` で、`echo-cancel-capture`（「録音」タブ）がホストの実マイクに接続され、参照側が現在使用中の出力（desktop は「録音」タブの `echo-cancel-reference` が出力の monitor に、spin713 は「再生」タブの `echo-cancel-playback` が出力スピーカーに）接続されていることを確認する。

実マイクと仮想マイクのそれぞれにおいて（spin713 では `Echo-Cancel Sink` へ音を出した状態で）、「スピーカー音のみ」「自分の声のみ」「両方同時」の順で録音・比較し、スピーカー音の回り込みが低減され、かつ自分の声が途切れないか確認する。なお、録音した音声をリアルタイムでスピーカーから再生して確認しないこと（ハウリングの原因となるため）。
出力デバイスを切り替えた際も、参照先・再生先と録音状態を再確認する。spin713 では Bluetooth 機器の再接続時にデフォルト出力が変わることがあるため、内蔵スピーカーでテストする場合はそれをデフォルト出力に明示的に設定しておく。

仮想マイクや仮想スピーカーが表示されない場合は `journalctl --user -u pipewire -b` でログを確認する。
指定した実マイクが存在しない場合、自動で他の入力へ切り替わることはなく、対象のマイクが認識されるまで待機する。
OS アップデート等で内蔵マイクの node.name が変更された場合は、`wpctl status -n` で名称を確認し、`hosts/<ホスト>/default.nix` の `echo_cancel_source` の設定を修正する。

## 入出力デバイスの変更・無効化

動作中に接続先を変更する場合は `pwvucontrol` から変更可能で、設定ファイルの修正や PipeWire の再起動は不要。

1. 「録音」タブ（spin713 では「再生」タブも）の表示設定を「全ストリーム」にする。
2. 「録音」タブで `Echo-Cancel Capture`（`echo-cancel-capture`）の入力元として、AEC を適用したい実マイクを選択する。`Echo-Cancel Microphone` 自身や出力の monitor は選択しないこと。
3. 参照する出力先を変更する。
   - **nixos-desktop**: 「録音」タブで `Echo-Cancel Sink`（`echo-cancel-reference`）の入力元として、除去したい音が出力されている monitor を選択する（スピーカーへの再生出力先は変更されない）。
   - **nixos-spin713**: 「再生」タブで `Echo-Cancel Playback`（`echo-cancel-playback`）の出力先として、音を鳴らしたい実スピーカーを選択する。
4. 通話アプリの入力設定を `Echo-Cancel Microphone`（spin713 では出力設定も `Echo-Cancel Sink`）にし、選択した機器で音声が正しく入出力されるか確認する。

起動時に使用される実マイクは [hosts/facts.dsl](../../hosts/facts.dsl) の事実 `echo_cancel_source(<ホスト>)` の設定に依存する。`wpctl status -n` で確認できる実マイクの node.name を記述し、仮想マイクや出力 monitor の名称は指定しないこと。
機能を無効化するには、[personal_pc](../../props/system/base.dsl) の右辺から `call_audio` を外し（spin713 では [hosts/purposes.dsl](../../hosts/purposes.dsl) の選択から `call_audio_virtual_sink(nixos-spin713)` も外し）、適用後に PipeWire を再起動する。
