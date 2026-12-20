# sshfs でデスクトップのファイルを編集する

外出先のラップトップ（`nixos-spin713`）から、デスクトップ（`nixos-desktop`）のファイルを sshfs でマウントして編集します。
デスクトップで動いているエージェントと同じファイルを、手元のエディタとツールで扱えます。

設定: [sshfs.dsl](../../props/editor/sshfs/sshfs.dsl)、[ng_remote.home.nix](../../props/editor/ng_remote.home.nix)、[gui_edit_on_home_server](../../props/editor/editor.dsl)、[tinymist_on_sshfs.home.nix](../../props/editor/sshfs/tinymist_on_sshfs.home.nix)、[direnv_on_sshfs.home.nix](../../props/editor/sshfs/direnv_on_sshfs.home.nix)。[hosts/nixos-spin713/default.nix](../../hosts/nixos-spin713/default.nix) のユーザーの `purposes` で利用目的 `program_on_home_server`（自分用サーバで作業する）を選ぶと `sshfs_editing` が入り、`gui_edit_on_home_server`（自分用サーバのファイルを ng で編集する）も選ぶと `ng-remote` コマンドが入る（[purpose-config.md](./purpose-config.md)）。無効にするにはユーザーの `purposes` から該当する利用目的を外す。

## `ng-remote` で開く

デスクトップが起動していて、両ホストが tailnet に参加していれば使えます（[tailscale.md](./tailscale.md) 参照）。
`ng-remote` は、デスクトップ（`serve_workspace`）の `~/sagyo/<プロジェクト>` を未マウントなら `~/mnt/<プロジェクト>` にマウントし、手元の [ng](./neovim/ng.md) で開きます。

```sh
ng-remote chaos-from-permutation-map
ng-remote chaos-from-permutation-map thesis/main.typ   # 開くファイルを指定する
ng-remote .                                            # ~/sagyo 全体を開く
ng-remote -l                                           # デスクトップの ~/sagyo 一覧を表示する
ng-remote -u chaos-from-permutation-map                # マウントを解除する
ng-remote                                              # 現在の sshfs マウント一覧と使い方を表示する
```

`ng-remote` で開いた `ng` では、デスクトップ側のエージェントがファイルを書き換えると、フォーカスを移さなくても 1〜2 秒で開いているバッファ（未保存の変更がないもの）と Typst のプレビュー（`:TypstPreview` および PDF）が自動で更新されます。

## 手動でマウントする

`ng-remote` を使わずに任意の場所へマウントしても、次節の対策は同じように適用されます。

```sh
mkdir -p ~/mnt/desktop
sshfs desktop-ts:/home/pomu/sagyo ~/mnt/desktop -o reconnect,ServerAliveInterval=60,dcache_stat_timeout=1,attr_timeout=1
fusermount3 -u ~/mnt/desktop   # 解除する
```

## sshfs 上で自動的に変わること

sshfs 上では、ファイルを読み書きするたびにデスクトップとの通信が発生します。
そのため、頻繁に書き込まれる生成物とキャッシュは、sshfs 上にあるときだけ手元に置きます。

| 対象 | sshfs 上での置き場所 | 詳細 |
|------|----------------------|------|
| Typst の PDF（tinymist） | `$XDG_RUNTIME_DIR/typst-out/` の下 | [lang-typst.md](./neovim/lang-typst.md) |
| direnv のキャッシュ | `~/.cache/direnv/layouts/<パスのハッシュ><パス>` | この文書の「設計」 |

direnv のキャッシュを作り直したいときは、該当するディレクトリを `~/.cache/direnv/layouts/` から削除します。

## 設計

findmnt のパスは [util_linux.nix](../../props/editor/sshfs/util_linux.nix) が返し、tinymist の PDF 対策（`tinymist_on_sshfs`）と direnv の対策（`direnv_on_sshfs`）がそれを import します。どちらも、自分用サーバ上でプログラミングする利用目的 `program_on_home_server` の右辺にあり、この利用目的は `programming` も含みます。
判定を FUSE 全体に広げないのは、FUSE であること自体は遅さや下記の問題と関係しないためです。

direnv のキャッシュを手元に置くのは、sshfs ではキャッシュが毎回作り直されるためです。
`.direnv` の中身は各 PC の `/nix/store` を指すリンクで、sshfs では 2 台が同じ `.direnv` を使います。`nixos-spin713` から sshfs 越しに入ると、nix-direnv が profile を存在しないと判定し、入るたびにキャッシュを作り直していました。片方の PC が作ったリンクの先が、もう片方の `/nix/store` に無いためと見ています。

リモート側のエージェントが書き換えたファイルを自動反映させるため、次の 3 つを組み合わせています。

1. **sshfs の属性キャッシュ短縮（`dcache_stat_timeout=1,attr_timeout=1`）**: sshfs 3.7.7 は既定で `dcache_timeout=20`（20 秒）の間 `stat` の結果をキャッシュするため、短縮しないとデスクトップ側の保存後も最大 20 秒間は古い更新時刻が返り、Neovim の `:checktime` が空振りします。
2. **`ng-remote` 限定の非同期バッファ監視（[ng-remote.lua](../../props/editor/ng-remote.lua)）**: 普段の Neovim 設定に `sshfs` 判定の分岐や常時タイマーを持ち込まないよう、`draft` と同じく `ng-remote` 起動時の `-c luafile` だけで読み込みます。メイン UI スレッドをブロックする同期 `:checktime` を毎秒直接呼ぶと回線瞬断時に画面が固まるため、非同期の `vim.uv.fs_stat` で更新時刻の変化を確認したときだけ `:checktime` を実行します。`:checktime` で読み直されなかった場合は、未保存の変更がないバッファに限り `:edit` で読み直します。sshfs の更新時刻は秒単位で、Neovim は 1 秒以内の更新時刻の差を「変更なし」とみなすため、前回からちょうど 1 秒後の書き換えは `:checktime` だけでは検知できないからです。
3. **`tinymist` の FUSE 向け `PollWatcher` パッチ（[overlays/default.nix](../../overlays/default.nix)）**: FUSE（sshfs）上ではリモート側の変更に対して Linux の `inotify` が発火しないため、`tinymist` 0.15.12 の標準実装（`RecommendedWatcher`）ではエディタで開いていない `#include` 先の `.typ` や図の変更が検知されません。`/proc/self/mountinfo` で FUSE 等のマウント上のパスだけ `notify::PollWatcher`（1 秒周期）に振り分けています（上流の [tinymist#2546](https://github.com/Myriad-Dreamin/tinymist/issues/2546) 対応後に削除）。
