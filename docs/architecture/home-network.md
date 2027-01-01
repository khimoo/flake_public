# 損失の多い回線での通信の設計

使い方: [損失の多い回線での通信](../howtouse/home-network.md)
実装: [network.dsl](../../props/network/network.dsl)、[outbound_proxy.dsl](../../props/network/outbound_proxy.dsl)、[outbound_proxy.nix](../../props/network/outbound_proxy.nix)（プロキシを通さない宛先）、[outbound-proxy.py](../../props/network/outbound-proxy.py)

自宅の回線は IPv4 の PPPoE で、夜間に 10〜16% のパケットを失う。RTT は約 50 ms、PMTU は 1454 で、IPv6 は使えない。この条件で困るのは次の二つである。

- 損失を混雑とみなす輻輳制御（CUBIC）は、損失のたびに送る速度を落とす。
- UDP の DNS は、1 パケットを失うと再送の待ち時間がそのまま表示の遅れになる。

名前解決の経路は [Tailscale の設計](tailscale.md#dns-over-tls-を使うホストでは-systemd-resolved-が振り分ける)に書く。

## ダウンロードにはサーバの BBR を使う

輻輳制御が効くのは送る側だけである。クライアントの BBR はアップロードを改善するが、ダウンロードの速度は相手のサーバの輻輳制御で決まり、こちらからは選べない。
そこで、BBR を使う自分用サーバまで ssh でつなぎ、外のサーバとの通信をそこで受け直す。損失の多い区間を流れるのは、サーバが BBR で送る ssh の TCP だけになる。このため、`serve_outbound_proxy` は `tcp_bbr` を要求する。

代償として、すべての接続が 1 本の TCP に載る。1 パケットの損失が、同時に流れるほかの接続も待たせる。HTTP/3 も使えなくなる。

## 既定でサーバを経由し、問題が出た宛先だけブラックリストで除外する

損失の原因は自宅回線そのものであり、通常のサーバ（CUBIC）の大半が遅くなる。遅い宛先を個別に列挙するホワイトリスト方式は、実ファイルや画像が別の CDN ドメインへ飛ぶため保守が続かない。そこで、`use_outbound_proxy` を選んだユーザーでは既定でプロキシを通し、問題が出た宛先だけを [outbound_proxy.nix](../../props/network/outbound_proxy.nix) の `blacklistDomains` に足すブラックリスト方式を採る。システム全体の `networking.proxy` はほかのユーザーにも入るので使わず、`home.sessionVariables` で選んだユーザーだけに絞る。

- **ブラウザ** は PAC を読み、SOCKS5 を直接使う。失敗したら `DIRECT` に移る。Firefox 162 は失敗したプロキシを既定で 30 分使わないので、`network.proxy.failover_timeout` を短くする。
- **ユーザーのセッションと `nix-daemon`** は、直結への切り替えを受け持つローカル HTTP プロキシ（`127.0.0.1:11081`）へ向ける。サーバが止まっていても自動で直結へ切り替わる。axios を使うプログラム（Heroic など）は `CONNECT` を使わず `https://` の URL をそのまま送るので、このプロキシが代わりに TLS でつなぎ、証明書を確かめる。`home.sessionVariables` はログインセッション経由でユーザーサービス（`collect_xsaved` など）にも引き継がれるため、クラウド IP で制限されるサービスが出たら `blacklistDomains` へ足すか `without-proxy` で外す。
- **`without-proxy`** はプロキシの環境変数を外して 1 コマンドだけ直結で動かす。逆に `all_proxy` を付けたい場面のために **`via-proxy`** も残す。

PAC と `no_proxy` の例外は一つの一覧（`localDomains ++ blacklistDomains`）から作る。`home.arpa` を含めるのは、[Web UI の名前](tailnet-web.md)がクライアント自身を指すからで、外すと開けなくなる。`127.0.0.1` を CIDR（`127.0.0.0/8`）と別に並べるのは、CIDR を解釈しないクライアントがローカルのサーバへプロキシ越しに繋ぐのを防ぐためである。PAC で名前を IP アドレスの範囲と比べると、ブラウザが手元で名前を引いて待つので、IP アドレスがそのまま書かれた URL だけを比べる。

## サーバが突然落ちると、直結まで 45 秒ほどかかる

サーバを普通に再起動すると ssh がすぐ切れ、以後の接続は直結になる。進行中のダウンロードは切れるが、Nix は取得をやり直す。

サーバが突然落ちたときや経路が切れたときは、ssh が `ServerAliveInterval` と `ServerAliveCountMax` で気づくまで待たされる。OpenSSH 10.6p2 の `-D` は、サーバ側で宛先につながる前に SOCKS5 の成功を返す（`channels.c` の `channel_decode_socks5`）。そのためプロキシは、この間の失敗を接続時に見分けられない。サーバから宛先につながらない場合も、成功のあとに接続が閉じるので、直結には切り替わらない。

## 信用できない人と共有するクライアントでは選ばない

SOCKS5 と HTTP のポートは、クライアントのすべてのローカルユーザーが使える。接続はサーバの中から出るので、サーバの `127.0.0.1` で待つサービスにも届き、[門番](tailnet-web.md)を通らない。共有する相手を信用できなくなったら、このプロキシを外すか、サーバの sshd の `PermitOpen` で宛先を絞る。

## 見直す条件

- IPv6（IPoE）が使えるようになり、夜間の損失がなくなったら、プロキシを外す。
- 1 本の TCP に載せることによる待ちが目立つなら、損失に強い UDP のトンネルを検討する。
- サーバの通信量や IP アドレスによる制限が問題になったら、ブラウザの PAC の例外を増やすか、ブラウザを経由の対象から外す。
