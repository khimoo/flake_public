# Tailnet Gate

Caddy の `forward_auth` から呼ぶ門番です。接続元が tailnet のどの端末かを `tailscale whois` で調べ、許した端末だけを通します。ログインのない Web UI を、tailnet の決まった端末にだけ見せるために使います。

## 使い方

```sh
tailnet-gate-auth --listen 127.0.0.1:8781 --self <この端末の名前> [--tailscale /path/to/tailscale]
```

門番は `GET /check?allow=<端末>,<端末>` に答えます。接続元のアドレスは `X-Tailnet-Peer` で受け取ります。

- 接続元の端末名（MagicDNS 名の先頭の部分）が `allow` にあれば 200、なければ 403 を返します。
- `X-Tailnet-Peer` がない要求と、2 つ以上ある要求は 400 にします。
- このマシン自身のアドレスとループバックは、`--self` の端末として扱います。サーバが自分の名前に接続するとき、tailnet のアドレスを使うとは限らないからです。
- `tailscale whois` の結果は 60 秒覚えます。
- 通さなかった接続は、`denied <アドレス> (device <端末名>)` としてログに出します。

Caddy の設定の例です。端末が送ってきた `X-Tailnet-Peer` は、`header_up` で接続元のアドレスに置き換えます。

```caddyfile
http://board.example:8780 {
	forward_auth 127.0.0.1:8781 {
		uri /check?allow=desktop,laptop
		header_up X-Tailnet-Peer {remote_host}
	}
	reverse_proxy 127.0.0.1:15280
}
```

## ビルド

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. { }'
```

`result/bin/tailnet-gate-auth` ができます。ビルドはテストも実行します。Nix を使わない場合は、`python3 tailnet_gate_auth.py` を直接実行します。

## テスト

Python 3.11 以上で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
