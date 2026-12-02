# Niri のセッション

使い方: [Niri](../howtouse/niri.md) / [キーの変換](../howtouse/keyboard-layers.md)
実装: [desktop.star](../../config/elements/desktop.star) / [niri_config.star](../../config/elements/niri_config.star) / [display_layout.star](../../config/elements/display_layout.star) / [quickshell_hub.star](../../config/elements/quickshell_hub.star) / [パッケージ](../../packages/niri/default.nix)

## ログイン画面とアプリの共通サービスを残す

GDM をログイン画面に使い、ユーザーのセッションを Niri にする。GDM 自身が GNOME Shell などに依存するため、GNOME という名前のパッケージがクロージャにないことを受け入れ条件にしない。確認する境界は、GNOME のユーザーデスクトップ、拡張、GNOME Remote Desktop、独自 Mutter 置換が有効になっていないこと。

画面共有には `xdg-desktop-portal-gnome` と GTK portal、認証情報には GNOME Keyring を残す。固定した [nixpkgs の Niri モジュール](https://github.com/NixOS/nixpkgs/blob/e21fec321d73511849707a7585e4ea155ee4bf40/nixos/modules/programs/wayland/niri.nix) がこの組を選ぶ。Secret Service を使う [Windows VM](windows-vm.md) の資格情報も同じ保管先を使うが、Niri での解錠とブラウザ認証・画面共有は実機確認が要る。

## 常駐サービスとホーム設定の境界

Quickshell ハブ（`quickshell-hub`）、`cliphist-watch`、`swayidle`、`kanshi` などの常駐サービスはシステムが提供するユーザーユニットで起動し、Home Manager に同名のデーモンを作らない。`swaylock` には設定ファイルを明示して、パッケージの既定の探索先に依存させない。単機能 UI のコンポーネント定義（`waybar` / `swaync` / `vicinae`）は比較・ロールバック用に `config/elements/` へ残している。

一方、Niri の設定ファイルは Home Manager 側（`~/.config/niri/config.kdl` と `~/.config/niri/generated.kdl`）へ一本化し、`/etc/niri/` のシステム既定は置かない。Niri を使う別ユーザー（`mase` 等）も各ユーザーの Home Manager で環境を管理する方針とし、基本操作のキー割り当てや見た目までシステムとホームで二重管理しない。個人の Niri、Quickshell ハブ、kanshi の設定は [Dev モード](../howtouse/dotfiles-mode.md) 経由の symlink とし、既定は Nix store、ライブ編集・GUI 保存時のみ各ユーザーの checkout へ切り替える（`switch` 時に自動で Nix store へ戻る）。

## ディスプレイ配置を GUI 編集と宣言的管理で両立する

ディスプレイ配置の GUI には nixpkgs 標準の `wdisplays` を使う（固定済み nixpkgs 26.05 の `wdisplays 1.3.0`、`artizirk/wdisplays` タグ `1.3.0`）。外部の独自 GUI（`kanshi-gtk4`・`kanshi_gui`・`monitoradlo`）を独自パッケージとして保守するより負担が小さく、`wdisplays 1.3.0` の `src/store.c` が `kanshi` 設定の読み書きと `kanshictl reload` による再読み込みを標準で備えるため。

- **ディレクトリ単位の symlink と Git 管理**: Home Manager ユーザーは `~/.config/kanshi` ディレクトリを `dotfiles-mode` 経由で結び（既定は Nix store、[Dev モード](../howtouse/dotfiles-mode.md) で `kanshi` を ON にしたときだけ checkout の [modules/home-manager/gui/kanshi/](../../modules/home-manager/gui/kanshi/config) を指す）、`dconf`（`network/cycles/wdisplays/save-kanshi-config`、`resources/wdisplays.gschema.xml`）で「Save to kanshi Config」を既定で有効にする。`wdisplays 1.3.0` は `g_file_set_contents`（一時ファイル作成後に `rename`）で書き戻すため、ファイル単位ではなくディレクトリ単位の symlink にしてリンク切れを防ぐ。GUI 保存後は `git diff` とコミットで宣言的に履歴を残し、他ホストへ共有する。
- **非 Home Manager ユーザーへのフォールバック**: `kanshi 1.8.0`（`emersion/kanshi` タグ `v1.8.0`、`main.c`）は既定で `$XDG_CONFIG_HOME/kanshi/config` のみを探し、無ければ終了する。`kanshi.service` はラッパ（`kanshi-session`）経由で起動し、ユーザーの `kanshi/config` が読めるならそれを、読めない場合（`mase` や checkout 未配置時）はリポジトリの同じ内容から生成した `/etc/kanshi/config` を渡す。
- **`output *` の汎用プロファイルを置かない**: `wdisplays 1.3.0`（`src/store.c` の `match_profile`）は接続出力数とプロファイル内の `output` 数が一致するとき `output *` に一致し、そのプロファイルを上書きする。1 画面構成を保存した際に `output *` が特定ディスプレイの解像度・倍率へ書き換わるのを防ぐため、既定ファイルには `output *` を置かない。`kanshi 1.8.0`（`config.c`・`main.c`）はプロファイル 0 件の設定を受け入れ、一致しない構成では出力を変更しないため、未知の単体接続にも干渉しない。
- **ホスト分岐を避ける**: `wdisplays 1.3.0`（`src/store.c` の `append_criteria`）は新規プロファイルの識別子に `Make Model Serial` を使うため、1 つの `kanshi/config` を `nixos-desktop` と `nixos-spin713` でそのまま共有できる（[構成の境界](configuration.md#ホストによる違いを受け持つ場所)）。
- **名前付きプロファイル切替・管理（`kanshi-switch`＋Quickshell ハブ連携）**: `wdisplays 1.3.0` には名前付きプロファイルの切替・起動時既定の変更・2 つ目以降の個別編集・削除の UI が無いため、[kanshi-switch.py](../../modules/home-manager/gui/kanshi-switch.py) が `fuzzel 1.14.1` と一時ファイル経由の `wdisplays --kanshi` 呼び出しを組み合わせてこれらを完結させる。起動時の既定は別状態ファイルを持たず `kanshi/config` 先頭へのブロック移動で宣言的に表す。編集中に `wdisplays 1.3.0`（`src/store.c`）が `kanshictl reload` を呼んで既存の先頭プロファイルへ巻き戻すのを防ぐため、`wdisplays` 実行中だけ `PATH` 先頭に no-op の `kanshictl` を置き、ウィンドウ終了後に本体 `config` を原子的差し替えして実 `kanshictl reload` / `switch` を実行する。日々の切替は [RightColumn.qml](../../modules/home-manager/gui/quickshell/hub/RightColumn.qml) が `kanshi-switch --status-json` を読んでピルボタン（既定に `★` 付き）として表示し、`quickshell_hub` の `requires` に `display_layout` を明示する。

## KDL の寄与と手編集を分ける

ホストや有効コンポーネントと連動する設定（XKB、環境変数、Quickshell ハブ・ロック・音量・画面回転などの寄与）だけを [niri_config.star](../../config/elements/niri_config.star) が `~/.config/niri/generated.kdl` に生成し、基本の操作キー・見た目・個人設定をまとめたホームの [config.kdl](../../modules/home-manager/gui/niri/config.kdl) から `include "generated.kdl"` で読み込む。同じファイル内で `input` や `binds` を重複させるとエラーになるが、別ファイルの節は合成される。include の後のキー割り当ては、同じキーの生成設定より優先される。[Niri 26.04 の ConfigPart](https://github.com/niri-wm/niri/blob/8ed0da44d974c32c6877d2f4630c314da0717ecb/niri-config/src/lib.rs) がこの区別を実装する。

寄与同士の同一キーや、値が異なる環境変数は confgen で拒否する。生成成功だけでは KDL の正しさを保証できないため、[構文の check](../../tests/elements/niri.nix) は、寄与なし・デスクトップ一式・センサー付きの設定を Niri 自身で読む。

XDG Autostart は `xdg-desktop-autostart.target` に統一する。`niri.service` がこれを要求する。dex を追加すると二重起動になる。アプリを直接 systemd サービスにしない理由と背景ワークスペースは [既定アプリ](default-apps.md) を参照。

## Niri の main を固定する

[パッケージ](../../packages/niri/default.nix) は、nixpkgs の Niri 26.04 のレシピを引き継ぎ、ソースを `niri-wm/niri@0e0d706c3bb7efec978ae4d16190a1c85755dbea`（2026-11-28 の main）に差し替える。ハブを Super 単押しで開くのに、修飾キー単独のバインドとリリース時のバインド（[PR #3621](https://github.com/niri-wm/niri/pull/3621)、`75db0a3c` で 2026-10-25 にマージ）が必要で、26.04 にはどちらもないため。

PR #3621 を含むタグ付きリリース（26.04 の次のリリース）が、`flake.lock` で固定した nixpkgs の `pkgs.niri` に入ったら標準パッケージへ戻す。そのときは `packages/niri` を削除し、[niri.star](../../config/elements/niri.star) の参照を `pkg("niri")` に変え、`niri-config-syntax` で生成 KDL を読めることを確かめる。リリースまでに構文が変わる可能性がある。

## Super 単押しは Niri のリリースバインドで受ける

ハブは `Mod pass-through=false { release { spawn "qs-hub-toggle"; }; }` で開閉する。リリースだけのバインドは、Mod を押している間にほかのキーかマウスボタンを押すと実行されないので、`Mod+H` などと共存できる。リリースだけのバインドは既定でアプリにも Mod のキーイベントを渡す。`pass-through=false` で止め、ハブを開く操作をフォーカス中のアプリに渡さない（固定した commit の [Key Bindings](https://github.com/niri-wm/niri/blob/0e0d706c3bb7efec978ae4d16190a1c85755dbea/docs/wiki/Configuration:-Key-Bindings.md)）。

keyd の `overload(meta, f24)` で Super 単押しを F24 に変える案は退けた。keyd が Super の押下・解放の間に Ctrl（修飾キーのガード）と F24 を挟むので、Windows VM（`sdl-freerdp`）で右 Alt の直後に Super を単押ししても、Windows には Super の単押しとして伝わらない。

アプリがショートカットを抑止している間は、Niri はこのバインドを実行せず、Mod をアプリへ渡す（同じ commit の [`should_intercept_key`](https://github.com/niri-wm/niri/blob/0e0d706c3bb7efec978ae4d16190a1c85755dbea/src/input/mod.rs)）。FreeRDP は右 Alt の直後だけ抑止を求めるため、Niri 上で `sdl-freerdp` が XWayland（`xwayland-satellite`）へ落ちて `keyboard-shortcuts-inhibit` が届かなくなるのを防ぐ目的で [windows_vm_gui.star](../../config/elements/windows_vm_gui.star) に `SDL_VIDEO_DRIVER=wayland,x11` を設定している。2026-12-03 に Niri（`0e0d706`）と Windows VM（`SDL_VIDEO_DRIVER=wayland`）で右 Alt → Super の動作を実機で確認した。

keyd 2.6.0 では、`layer(meta)` の単押しにガードの Ctrl は付かない。デスクトップの ◇ + 右 Alt（ターボの切り替え）では、Super を離すときに Ctrl が挟まる。この Ctrl で Niri のリリースバインドが取り消され、ハブは開かない（[keyboard.c](https://github.com/rvaiya/keyd/blob/v2.6.0/src/keyboard.c) の `OP_LAYER` と `update_mods`、`keyd` の `test-io` で確認）。
