# 損失の多い回線での通信

夜間にパケットの損失が増える回線で、通信を速く安定させるための設定です。次の 4 つを別々に選べます。

| 選ぶもの | 選ぶ場所 | 働き |
|---|---|---|
| `tcp_bbr` | [hosts/purposes.dsl](../../hosts/purposes.dsl) のホストの選択 | このホストが送る TCP を、損失があっても遅くなりにくくする |
| `dns_over_tls` | hosts/purposes.dsl のホストの選択 | OS 全体の名前解決を暗号化した TCP で行う |
| `serve_outbound_proxy` | `use_outbound_proxy` の右辺が引き込むサーバの規則 | ほかのホストの通信を、このサーバから外へ出す |
| `use_outbound_proxy` | hosts/purposes.dsl のユーザーの選択 | このユーザーのセッション・Firefox・Zen と `nix-daemon` の通信を、そのサーバ経由にする |

ブラウザの DNS over HTTPS は、Firefox と Zen を使う全員に入ります（[ブラウザ](browsers.md#名前解決dns-over-https)）。

設計: [損失の多い回線での通信の設計](../architecture/home-network.md) / [Tailscale の設計](../architecture/tailscale.md)
実装: [network.dsl](../../props/network/network.dsl) / [outbound_proxy.dsl](../../props/network/outbound_proxy.dsl) / [outbound-proxy.py](../../props/network/outbound-proxy.py)

## 使い始める

1. [hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に `use_outbound_proxy(<ホスト>, <ユーザー>)` を選んで構成を適用します。サーバの規則 `serve_outbound_proxy` は `use_outbound_proxy` の右辺から引き込まれ、サーバのホストは同ファイルの事実 `service_host(outbound_proxy)` と `service_user(outbound_proxy)` で決まります（現在は nixos-oci の pomu。同じ事実を二重に定義すると評価が止まります）。
2. Firefox と Zen を再起動し、端末のセッション環境変数（`http_proxy` / `https_proxy`）を反映するため再ログイン（または新しいセッションを開始）します。
3. `fq` を既存のネットワークインタフェースにも効かせるため、都合のよいときに両方のホストを再起動します。BBR は、適用後に張った TCP 接続から効きます。

やめるときは、選択から `use_outbound_proxy` を外して適用します。サーバの規則はクライアントから引き込まれるので、クライアントとサーバの両方が一緒に消えます。

## 動いているか確かめる

BBR:

```sh
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc net.ipv4.tcp_mtu_probing
```

DNS over TLS:

```sh
resolvectl status                  # Global に +DNSOverTLS と DNS Domain: ~. が出る
resolvectl query example.com       # 「Data was acquired via local or encrypted transport: yes」が出る
getent ahostsv4 nixos-oci          # tailnet の短縮名。100. で始まるアドレスが返る
getent ahostsv4 nixos-spin713.local   # Avahi が引く LAN の名前（相手が起動しているとき）
```

プロキシ:

```sh
systemctl --user status outbound-proxy-tunnel   # サーバへの ssh
systemctl status outbound-proxy                 # 端末・nix-daemon が使う HTTP プロキシ
curl https://checkip.amazonaws.com              # サーバのアドレスなら、サーバを経由している
without-proxy curl https://checkip.amazonaws.com # 回線のアドレス（直結）
```

ブラウザは、同じ URL を開いて確かめます。

## 特定のサイト・コマンドだけ直結にする（ブラックリスト）

クラウド IP の制限や CAPTCHA など、特定のサイトで問題が出たときは [outbound_proxy.nix](../../props/network/outbound_proxy.nix) の `blacklistDomains` にドメイン（例: `"example.com"`）を足して適用します。足したドメインとそのサブドメインは、ブラウザ（PAC）・端末・`nix-daemon` のすべてから自動で直結へ除外されます。

その場だけ 1 コマンドを直結で動かしたいときは `without-proxy` を使います。

```sh
without-proxy curl https://checkip.amazonaws.com
```

環境変数を読まないプログラムと、`ssh`（`git@github.com:` の clone も含む）にはプロキシは効きません。`all_proxy` も付けて明示的にプロキシへ通したいときは `via-proxy <command>` を使います。

## うまくいかないとき

### サーバを経由しない

サーバにつながらない間は、自動で直結します。ブラウザは最長 1 分後にサーバを試し直します。

```sh
journalctl --user -u outbound-proxy-tunnel -e
journalctl -u outbound-proxy -e     # 直結に切り替えた宛先と理由
ssh -o BatchMode=yes oci-ts true    # サーバに入れるか
```

### 通信が 1 分ほど止まる

サーバが突然落ちると、ssh が切断に気づくまで待たされます（[設計](../architecture/home-network.md#サーバが突然落ちると直結まで-45-秒ほどかかる)）。すぐに直結するには、転送を止めます。

```sh
systemctl --user stop outbound-proxy-tunnel    # 戻すときは start
```

### サイトが地域の違いやロボットの確認で使えない

サイトからはサーバのアドレスで接続しているように見えます。恒久的に直結へ除外するには [outbound_proxy.nix](../../props/network/outbound_proxy.nix) の `blacklistDomains` にそのドメインを足して適用します。一時的に切り替えるだけなら、ブラウザの設定の「ネットワーク設定」で「プロキシーを使用しない」を選びます（ブラウザを再起動すると宣言した設定に戻ります）。

### 外部の名前が引けない

DNS over TLS は TCP の 853 番を使い、使えない回線でも平文には切り替わりません。

```sh
resolvectl query example.com
journalctl -u systemd-resolved -e
```

853 番が塞がれた回線で急いで使うときは、その場だけ平文を許します。`eth0` は `ip route show default` に出るインタフェースに置き換えます。

```sh
sudo resolvectl dns eth0 1.1.1.1
sudo resolvectl domain eth0 '~.'
sudo resolvectl dnsovertls eth0 no
```

元に戻すには `sudo systemctl restart NetworkManager` を実行します。

## 未確認

Firefox と Zen の再起動後の動作、Avahi の `.local` 名前解決（`nixos-spin713` 停止中のため）、および `nixos-spin713` への実機適用は未確認です。`nixos-oci` と `nixos-desktop` での BBR・DoT・プロキシ経由の夜間速度は確認済みです。
