# マシン間 SSH の設計

使い方: [マシン間 SSH](../howtouse/machine-ssh.md)
実装: [ssh.dsl](../../props/network/ssh.dsl)、[ssh.nix](../../props/network/ssh.nix)、[ssh_server.nixos.nix](../../props/network/ssh_server.nixos.nix)、[ssh_host.nixos.nix](../../props/network/ssh_host.nixos.nix)、[ssh_host_tailnet.nixos.nix](../../props/network/ssh_host_tailnet.nixos.nix)、[authorize_lan_key.user.nix](../../props/network/authorize_lan_key.user.nix)、[lan_ssh_key.home.nix](../../props/network/lan_ssh_key.home.nix)、[owner.nix](../../hosts/owner.nix)

ssh のログインを受け付けるユーザーがいる NixOS ホストへ、ほかのホストから `ssh <短縮名>` または `ssh <短縮名>-ts` で接続できるようにする。
リモートビルド（[remote-build.md](./remote-build.md)）はこの上に乗る。

## 2 点間の規則 `ssh_route` で接続元と接続先を同時に結ぶ

SSH 接続に必要な設定を、接続元と接続先の両側へ 1 つの規則から導出する。

- `ssh_server(m)`: sshd を動かし、mDNS で名前を知らせる。
- `authorize_lan_key(m, u)`: 持ち主の値 `lan_public_key` をアカウント `u` の `authorized_keys` に入れる。
- `lan_ssh_key(m, u)`: 共通秘密鍵 `~/.ssh/id_lan` をユーザー `u` のホームに置く。
- `ssh_host(client, server, su)`: `server` の `ssh_server` と `authorize_lan_key` を要求し、`client` に LAN 用の `Host <短縮名> <server> <server>.local` ブロックを書く。
- `ssh_host_tailnet(client, server, su)`: `ssh_host` と両側の `tailscale` を要求し、`client` に tailnet 用の `Host <短縮名>-ts` ブロックを書く。
- `ssh_route(client, cu, server, su)`: `ssh_host_tailnet` と `lan_ssh_key(client, cu)` を合わせる。

単一母艦を持つ自分用サービスのクライアント規則（`use_xsaved`、`remote_build` など）は、事実 `service_host(<サービス>)` と `service_user(<サービス>)` を引いて `ssh_route` を呼ぶ。これにより、必要な接続先への `Host` ブロックだけが生成され、sshd のないホストへの接続設定や、公開鍵のないアカウントへのログイン名は構成上作られない。

`ssh <短縮名>` で接続するには、認証、名前解決、ホスト鍵の受け入れが要る。
名前解決は avahi の mDNS（LAN の外では tailnet の MagicDNS を引く `<短縮名>-ts`、[tailscale.md](./tailscale.md)）に任せ、認証とホスト鍵の扱いと短縮名を `ssh_host` / `ssh_host_tailnet` が作る。

## 鍵は用途で名付ける

`~/.ssh/id_lan` は LAN の中のマシン同士に、`~/.ssh/id_github` は GitHub に使う。GitHub 用の `Host` ブロックは [github_ssh.nixos.nix](../../props/development/github_ssh.nixos.nix) が書き、GitHub 用の鍵を置くコンポーネント（`personal_files`、`agent_links`）が右辺に挙げる。
`id_ed25519` のようなアルゴリズムの名前にすると、1 本に複数の役割が載っても気づけない。
この repo では `~/.ssh/id_ed25519` が LAN と GitHub を兼ねていて、GitHub の鍵を作り直したときに LAN の接続まで壊れた。

## LAN の認証は全マシン共通の 1 本にする

新しいマシンで要る作業は age 鍵を置くことだけになり、マシンを足すときに既存の全マシンで switch しなくて済む（`authorized_keys` が変わらないため）。
代わりに、マシンごとに失効させられない。1 台をなくしたら `lan_ssh_key` を作り直し、全マシンで switch する。3 台の規模では、増やすたびに全マシンで switch する手間を消すほうが効く。

マシンごとの鍵にしていた理由は、同じ SSH 鍵を `ssh-to-age` で変換して sops の復号にも使っていたことで、1 本漏れると全部の秘密が危うかった。
今は復号の種は独立した age 鍵（`~/.config/sops/age/keys.txt`）で、`id_lan` は LAN へのログインにしか使えない。

## 鍵は実行するユーザーの home から読む

`Host` ブロックの `IdentityFile` は `~/.ssh/id_lan` で、一般ユーザーも root も自分の home を見る。ほかのユーザーの絶対パスを共有しない。鍵を持たないユーザーでは、この指定は読み飛ばされる。

root は `id_lan` を持たないので、`sudo nixos-rebuild --build-host` のように root として SSH すると失敗する。`--build-host` は `sudo` を付けずに `--sudo` で実行する（[remote-build.md](./remote-build.md)）。
この手順は ssh-agent に頼らないので、`IdentitiesOnly yes` でも通る（2026-09-16 に spin713 から確認）。

例外は常設のリモートビルダーで、nix-daemon（root）が `/etc/nix/machines` の `sshKey` でユーザーの `id_lan` を絶対パスで読む（[remote-build.md](./remote-build.md#鍵はユーザーの-id_lan-を絶対パスで読む)）。

## 鍵は ssh で接続するコンポーネントが有効なユーザーにだけ配る

ほかのホストへ ssh で接続するコンポーネント（`use_xsaved`、`remote_build` など）が右辺の `ssh_route` を通して `lan_ssh_key` を入れ、そのユーザーだけが共通鍵を受け取る。クラウド VM（`nixos-oci`）のように接続を受けるだけのホストには `lan_ssh_key` が入らない。

ホストのファイルの `lan_ssh = true` で選ぶ案は退けた。鍵が要る理由（ssh で接続するコンポーネント）と鍵を配る指定が別の場所になり、コンポーネントを選んだのに鍵がない状態や、コンポーネントをやめたのに鍵だけ残る状態を構成の評価が止められない。

## ホスト鍵は accept-new で受け入れる

初回の接続ではホスト鍵を自動で受け入れ、以後の変更は拒否する。家庭の LAN の脅威にはこれで足りる。
`programs.ssh.knownHosts` にホスト鍵を直接書く案は、入れ直すたびに書き換えが要るので退けた。
`--build-host` の SSH では実行ユーザーの known_hosts に、常設のリモートビルダーでは root の known_hosts に、同じ設定で追加される。

## セキュリティ

- repo に入るのは `hosts/owner.nix` の公開鍵と、age で暗号化した `secrets/secrets.yaml` だけ
- 全マシンの秘密鍵は同じ鍵なので、1 台が侵害されたら LAN の認証を全部作り直す
- `PasswordAuthentication = false` で、鍵の認証しか受け付けない
- 対象は NixOS ホストだけで、standalone home-manager（macOS）には `id_lan` を配らない

## 見直す条件

- マシンの台数や共有する人が増えたら、マシンごとの鍵か SSH の証明書（CA）に戻す
