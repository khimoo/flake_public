# ユーザー管理の設計

使い方: [ユーザー管理](../howtouse/users.md)
実装: [hosts/](../../hosts/) と [hosts/common.nix](../../hosts/common.nix)

## ユーザーと権限の導出

`hosts/<ホスト>/default.nix` の `users` から、factory が OS アカウントと Home Manager の管理対象を作る。同じ人の一覧を手で合わせずに済む。アカウントは利用目的によらず作るので、誰の `purposes` を変えても、アカウントは消えない。

権限はアカウントの項目ではなく、[hosts/purposes.dsl](../../hosts/purposes.dsl) で選ぶ。`system_administration` が wheel を、`passwordless_rebuild` が nixos-rebuild の NOPASSWD を、`network_manager_access` が networkmanager グループを付与する。今は全アカウントが `network_manager_access` を選んでいる。audio は `music_production` が利用目的 `make_music` を選んだユーザーに、libvirtd は `windows_vm` が有効なユーザーに付与する。

## nixos-rebuild の NOPASSWD

更新中に sudo の認証期限が切れても適用を続けられるよう、`passwordless_rebuild` を選んだ管理者は `/run/current-system/sw/bin/nixos-rebuild` をパスワードなしで実行できる。

ユーザーが指定する flake には root で動く activation を含められるため、この権限は実質的に root 権限を委ねる。コマンド名の限定を安全境界とみなさず、既に管理者として信頼するユーザーだけに付与する。

## 個人設定の分離

`home_manager = false` のユーザーには、OS アカウントと、DSL で選んだシステム側の設定だけを作る。ホームの設定（`home.*` の要求や `home.unsafe`）を求める規則を選ぶと、ユーザー名を示して評価を止める。Home Manager のユーザーには本人向けに選ばれた利用目的を適用し、ユーザーごとの値は本人の項目から読む。リポジトリの持ち主の値（`hosts/owner.nix` の Git identity、秘密の配置先など）は、値を使うコンポーネントが選ばれたユーザーにだけ反映し、ほかのユーザーには渡さない。

ホストと全ユーザーの選択は一度にコンパイルし、各ユーザーの要求を本人の `users.users.<名前>` と `home-manager.users.<名前>` に置き換えてから合わせる。ホーム側は各ユーザーで評価するため、鍵の復号先と checkout は本人のホームから作る。制約と検証は [構成の境界](configuration.md) を参照。

## ホームの管理を本人に任せる

ホームだけを変えるために、管理者の権限と NixOS の再構築が要るのは釣り合わない。`home_manager = false` のユーザーは、[自分の flake](../howtouse/users.md#自分の-flake-でホームを管理する)でホームを管理できる。所有者のように NixOS と一緒に適用する方式も残し、移行は求めない。

一つのホームを二つの Home Manager が管理すると、互いのリンクを消し合う。本人の flake の activation は、今の NixOS に同じユーザーの `home-manager-<ユーザー名>.service` があれば、ホームを変える前に止まる。逆に、本人が管理しているホームを後から NixOS 側の管理に加えたことは検出しない。管理者が本人と決める。

本人の要求が管理者の構成に入る経路は作らない。`plan.standalone` は `home.*` 以外の要求を含む規則を評価時に拒否する。システムの設定を増やせるのは、このリポジトリを適用できる管理者だけである。権限の規則も同じで、働くのは管理者が [hosts/purposes.dsl](../../hosts/purposes.dsl) でその人に選んだときだけである。本人が自分の flake で `system_administration` を選んでも、OS アカウントには何も入らず、ホームの評価が止まる。詳細は[利用目的から設定を決める仕組み](purpose-config.md#ホームだけの構成)を参照。
