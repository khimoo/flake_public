# Tailscale（LAN 外からのデスクトップ利用）

自宅 LAN の外から tailnet 経由でデスクトップに SSH 接続したり、ビルド処理をデスクトップに委任したりするための設定です。
`tailscaled` は、[tailnet.dsl](../../props/network/tailnet.dsl) の `tailscale(m)` を要求する利用目的を選んだホストで有効になります。無効にするには、[personal_pc](../../props/system/base.dsl) の右辺から `tailscale` を外し、`tailscale` を要求する利用目的（`remote_build`、`ssh_route`、自分用サーバのクライアントなど）も [hosts/purposes.dsl](../../hosts/purposes.dsl) から外します。残っている要求は、DSL から `tailscale` を検索して調べます。

設計ドキュメント: [Tailscale の設計](../architecture/tailscale.md)

## 外出先からデスクトップに接続する

接続用ホスト名の末尾に `-ts` を付けて接続します：

```sh
ssh desktop-ts      # = pomu@nixos-desktop（MagicDNS）
ssh spin713-ts      # デスクトップからラップトップへ接続
```

認証には LAN 内と同様に `~/.ssh/id_lan` を使用します（[machine-ssh.md](./machine-ssh.md) を参照）。
LAN 内であれば `ssh desktop`（mDNS）も使用可能です。tailnet に参加していれば、LAN 内からでも `desktop-ts` で接続できます。

負荷の大きい作業を行う際は、デスクトップに SSH 接続した上で Neovim や cargo などを実行してください。

ラップトップでのビルドは、外出先からでも tailnet 経由で自動的にデスクトップへ分散されます（[remote-build.md](./remote-build.md)）。`--build-host` で個別に指定する場合は、[remote-build.md の「LAN の外からビルドする」](./remote-build.md#lan-の外からビルドする) を参照してください。

## 外出先からデスクトップの GUI アプリを使う（waypipe）

クライアントで `use_remote_desktop(m, u)` を選ぶと、事実 `service_host(remote_desktop)` と `service_user(remote_desktop)` が指すサーバ側へ自動的に `serve_remote_desktop` が導出されます。両方のホストに構成を適用します。サーバで GUI にログインしておく必要はありません。

クライアントの Niri の端末で、サーバで動かすコマンドを指定します。

```sh
remote-desktop kitty
remote-desktop --video mpv ~/movie.mkv   # 動画や 3D など、画面全体が動き続けるアプリ
```

アプリのウィンドウが手元に開きます。X11 アプリも同じコマンドで使えます。終わるときは、アプリのウィンドウを閉じます。
引数の中の `~` や `*` は手元のシェルが展開します。サーバ側で展開するときは、`remote-desktop sh -c 'mpv ~/*.mkv'` のように引用符で囲みます。

- 接続が切れるとウィンドウは消え、多くのアプリは終了します。作業はこまめに保存してください。残したい端末の作業は、`ssh desktop-ts` の中の tmux などで動かします。
- 音声は転送しません。アプリの音はサーバ側で鳴ります。
- サーバのローカルセッションで同じアプリが動いていると、ウィンドウがサーバの画面に開くことがあります。そのときは、サーバ側のアプリを終了してから開き直します。

tailnet 越しの実機での動作は未確認です。確認した範囲は [設計](../architecture/tailscale.md#gui-アプリは-waypipe-で手元に表示する) にあります。

## 出かける前の確認事項

1. デスクトップの電源が入っており、tailnet に参加していることを確認する：
   ```sh
   ssh desktop 'tailscale status'
   ```
   一覧に `nixos-desktop` と `nixos-spin713` が表示されているはずです。
2. デスクトップのキー期限切れ（Key Expiry）が無効化されていることを確認する（Admin Console の Machines ページで確認。手順は次節の 4 を参照）。
3. ラップトップを LAN 以外の回線（スマホのテザリングなど）に接続し、tailnet 経由で接続できるかテストする：
   ```sh
   ssh desktop-ts 'echo ok'
   tailscale ping nixos-desktop
   ```
   `tailscale ping` の応答に `via DERP` と表示される場合は中継サーバー経由です。接続は可能ですが低速になります。
4. GUI アプリを使う場合は、外部回線から `remote-desktop kitty` を実行し、表示と入力を試す。デスクトップの再起動後、GUI にログインする前の状態でも試す。

外出中にデスクトップの NixOS 世代（generation）を切り替えると、ネットワークや sshd、tailscaled を破損する変更が含まれていた場合、帰宅するまで復旧できなくなります。
**外出中はデスクトップ上で `switch` を実行しないでください。**

## ホストを tailnet に参加させる

新しいホストを追加した際や、OS を再インストールした際に実行します。1 ホストにつき最初の 1 回のみ行えばよく、認証状態は `/var/lib/tailscale` に保存されるため再起動後も保持されます。

1. 対象ホストで `switch` を実行する（個人の2台では `machine_*` の依存に `tailscale` が含まれています）
2. 対象ホスト上で以下を実行する（LAN 内であれば `ssh desktop` 経由でも可）：
   ```sh
   sudo tailscale up
   ```
   表示された URL を任意の端末のブラウザで開き、Tailscale アカウントでログインして認証します。
3. 参加状態を確認する：
   ```sh
   tailscale status                 # 自ホストと接続対象の両方が表示されるか確認
   getent ahostsv4 nixos-desktop    # 相手のホスト名を名前解決。100. で始まる IP アドレスが返れば OK
   ```
   ※自ホストの名前解決を試すとローカル IP アドレスが返ってしまうため、確認には必ず相手のホスト名を使用してください。
4. 常時稼働させるホスト（デスクトップ）は、Admin Console の Machines ページにある各行右端のメニューから「Disable Key Expiry」を選択します。デフォルトの有効期限は 180 日であり、期限が切れると再認証するまで tailnet から除外されます。

外出先からデスクトップへアクセスする経路は tailnet のみとなるため、デスクトップの `tailscale up` は必ず出かける前に LAN 内で済ませておいてください。

## ラップトップで tailnet から一時的に切断する

```sh
sudo tailscale down   # 一時切断
sudo tailscale up     # 再接続（認証済みであればブラウザは開きません）
```

切断中は `-ts` の接続名は使用できません。ただし、LAN 内での `ssh desktop` などには影響しません。

## トラブルシューティング

### `Could not resolve hostname nixos-desktop`

手元のホストが tailnet に参加していないか、MagicDNS の設定が `resolv.conf` に反映されていません。

```sh
tailscale status             # Logged out や Stopped の場合は sudo tailscale up を実行
cat /etc/resolv.conf         # nameserver 100.100.100.100 および search <tailnet名>.ts.net が存在するか確認
resolvectl status tailscale0 # dns_over_tls を選んだホストの場合。DNS Servers と DNS Domain に上と同じ値が出るか確認
```

`dns_over_tls` を選んだホストの `resolv.conf` は `nameserver 127.0.0.53` になるのが正常です（[設計](../architecture/tailscale.md#dns-over-tls-を使うホストでは-systemd-resolved-が振り分ける)）。

`tailscale status` が正常なのにどちらにも反映されていない場合は、`journalctl -u tailscaled` で `dns:` から始まるログを確認してください。
また、Admin Console の DNS ページで MagicDNS が無効になっている場合も短縮ホスト名は解決できません。

### `tailscale status` に `nixos-desktop-1` のような名前で表示される

同じホスト名の古い端末が tailnet 上に残っており、新規端末に連番が付与されています。
Admin Console の Machines ページから古い端末を削除し、新しい端末のホスト名を `nixos-desktop` に修正してください。接続用ホスト名 `desktop-ts` は `nixos-desktop` を名前解決するため、不一致があると接続できません。

### `remote-desktop` でウィンドウが開かない

1. `ssh desktop-ts 'echo ok'` が通るかを確認します。
2. サーバ側のコマンドが見つかるかを確認します。パスが表示されない場合は、サーバに `serve_remote_desktop` を含む構成が適用されていません。
   ```sh
   ssh desktop-ts 'command -v waypipe xwayland-satellite'
   ```
3. 手元の Niri の端末で実行しているかを確認します。`echo $WAYLAND_DISPLAY` が空なら、表示先がありません。
4. `--video` を付けたときだけ失敗する場合は、外して実行します。
5. waypipe のログを見るには、直接実行します。
   ```sh
   nix shell nixpkgs#waypipe -c waypipe --debug --xwls ssh desktop-ts kitty
   ```

### `ssh desktop-ts` がタイムアウトする

`tailscale status` でデスクトップの状態を確認してください。`offline` になっている場合、デスクトップの電源が切れているか、サスペンド状態になっているか、ネットワークから切断されています。
tailnet 経由でサスペンドから復帰させることはできないため、帰宅するか、自宅にいる人に電源を入れてもらう必要があります。
なお、デスクトップは無操作で自動サスペンドしないよう設定されています（[../architecture/tailscale.md](../architecture/tailscale.md)）。手動でサスペンドした場合や、停電などで終了した場合は自動復帰しません。

ラップトップ（`ssh spin713-ts`）は、電池で動いているときは無操作 30 分でサスペンドします。外から使う間は AC 電源につないでおいてください。
