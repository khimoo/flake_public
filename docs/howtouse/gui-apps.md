# GUI アプリの管理

設計: [構成の境界](../architecture/configuration.md) / [デフォルトアプリ](../architecture/default-apps.md)
実装のエントリポイント: [gui_apps.home.nix](../../props/gui/gui_apps.home.nix) / [web_browsing.nix](../../props/browser/web_browsing.nix)

## 追加・削除の手順と場所

アプリはユーザーの利用目的ごとに選びます。[hosts/purposes.dsl](../../hosts/purposes.dsl) の選択に、`web_procedures`（右辺の `web_browsing` が Zen を既定ブラウザにし、Firefox、Brave、Google Chrome も入れる）、`draw`（右辺の `inkscape`）、`work_ss`（右辺の `teams_dispatcher`）などを挙げます（[purpose-config.md](./purpose-config.md)）。無効にするには選択から対応する利用目的を外します。kitty とフォントは [gui.home.nix](../../props/gui/gui.home.nix) が担当します。`gui`、`desktop`、`japanese_input` は、desktop と spin713 では `personal_pc` の右辺から、会社 PC では選択の `gui(nixos-work-wsl, nixos)` から入ります。

規則の右辺に `gui_apps` を含め、`home.local.gui_apps.<アプリの名前>` の各欄にアプリを書きます。[gui_apps.home.nix](../../props/gui/gui_apps.home.nix) がパッケージ、描画に使う GPU、Wayland 起動設定、MIME タイプの関連付けをまとめます。[資料を読む規則](../../props/notes/notes.dsl) では次のように PDF を開くアプリを指定します。

```text
home.local.gui_apps.zathura_pdf.pkg(m, u) = pkgs.zathura,
home.local.gui_apps.zathura_pdf.gpu(m, u) = "main",
home.local.gui_apps.zathura_pdf.desktop(m, u) = "org.pwmt.zathura-pdf-mupdf.desktop",
home.local.gui_apps.zathura_pdf.mime(m, u) = ["application/pdf"]
```

パッケージを式で組み立てるアプリ（flake の入力から取るもの、`programs.*` の `finalPackage`、`callPackage` するもの）は、エントリ全体を Home Manager のモジュールの `local.gui_apps.<アプリの名前>` に書きます（例: [obs.home.nix](../../props/media/obs.home.nix)）。

zathura は形式ごとに別の .desktop（`org.pwmt.zathura-pdf-mupdf.desktop`、`org.pwmt.zathura-djvu.desktop` など）を持つため、同じパッケージを形式ごとのエントリに分けて書きます。

エントリを削除すると、エントリから自動生成される設定もすべて削除されます。ただし、独立して定義されている外部設定への参照関係は別途確認してください。ターミナルエミュレータは専用のモジュールが担当します。Firefox、Zen、Brave、OBS は `programs.*` のモジュールがパッケージを入れるので、エントリには `external = true` を書きます。また、Discord、Slack、Spotify、Zoom などの URL スキームも各エントリの `mime` で指定します。.desktop の名前や実行ファイルの名前は コンポーネント定義からは調べられないので、`desktop` と `bin` に書きます。Wayland 起動は `wayland = true` で指定します。Obsidian の導入とスキーム登録は [obsidian.home.nix](../../props/notes/obsidian.home.nix) で管理します。パッケージと上の生成設定だけで足りるアプリは、`gui_apps` に寄与するだけの規則にします（例: [apps.dsl](../../props/gui/apps.dsl) の `zoom`）。それ以外の設定も持つ GUI アプリのコンポーネント（例: [inkscape.home.nix](../../props/media/inkscape.home.nix)、[media.dsl](../../props/media/media.dsl)）も、右辺に `gui_apps` を挙げます。どちらも、アプリを使う利用目的のコンポーネントの右辺から参照します。

## 既定ブラウザの変更と更新

[web_browsing.nix](../../props/browser/web_browsing.nix) と [Home Manager の設定](../../props/browser/web_browsing.home.nix) が参照するブラウザと、対応する DSL の依存先を合わせて変更します。通常のリンクと HTML の関連付けが一緒に変わり、Teams のリンクは引き続き Junction へ渡されます。

Zen 本体は [zen_browser.nix](../../props/browser/zen_browser.nix) で、[zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake) の Home Manager モジュールを使って導入します。Beta 版を使い、バージョンは `flake.lock` で固定しています。更新は `nix flake update zen-browser` を実行し、[検証ガイド](validation.md) に従って確認します。設定の反映方法は [README](../../README.md) を参照してください。

Firefox と Zen の拡張機能、pref、同期の分担は [ブラウザ](./browsers.md) にまとめています。

## アプリが描く GPU を選ぶ

どのエントリにも `gpu` を書きます。書かないと評価が止まります。GPU が 1 枚のホストでは、この値は使われません。

| `gpu` | 描く GPU | 選ぶアプリ |
|---|---|---|
| `"main"` | 計算とゲームの GPU（`gpu_device`） | ブラウザ、動画、3D、お絵かきなど。迷ったらこちら |
| `"compositor"` | Niri と同じ GPU（`compositor_gpu_device`） | チャットのように、描画が軽くて開いたままにするアプリ |

Chromium 系のアプリ（Electron と CEF を含む）は、`DRI_PRIME` を見ずに Niri と同じ GPU を選びます。`bin` に実行ファイルの名前を書き、`wayland = true` か `chromium = true` のどちらかを付けると、起動の引数でも GPU を指定します。nixpkgs のラッパーが `NIXOS_OZONE_WL` を読むアプリには `chromium = true` を使います。付け忘れると、パッケージのビルドが `contains a Chromium/Electron launcher` で止まります。

GPU が 2 枚のホストでは、`gui_apps_use_gpu(<ホスト>, <ユーザー>)` を選びます。使う GPU は [hosts/facts.dsl](../../hosts/facts.dsl) の `gpu_device`、`gpu_id`、`compositor_gpu_device` に書きます。Niri が描く GPU も、同じ事実から決まります。

`local.gui_apps` を通さずに `.desktop` を持つパッケージをホームに入れると、`installs <名前>.desktop without local.gui_apps registration` でビルドが止まります。エントリを `local.gui_apps` に移してください。端末で動くアプリ（`Terminal=true`）、Anki、`xdg.desktopEntries` は対象外です。

### 「Niri の GPU で描いています」と通知されたとき

`gui-gpu-audit.timer` が 2 分ごとに、Niri の GPU だけを使うプロセスを調べます。`gpu = "compositor"` を選んでいないアプリが 2 回続けて見つかると、アプリの名前と PID を 1 度だけ通知します。

1. 通知のアプリが `local.gui_apps` にあるかを調べます。無ければ追加します。
2. あるのに通知された Chromium 系のアプリは、`chromium = true` と `bin` を確かめます。
3. Niri の GPU で描いてよいアプリなら、`gpu = "compositor"` に変えます。

変更は、`switch` の後に起動し直したアプリから効きます。

調査そのものの失敗は、`journalctl --user -u gui-gpu-audit` で確かめます。

### 設計

- GPU は `.desktop` ではなく、パッケージの実行ファイルを包んで選びます。端末、別のアプリ、D-Bus から起動しても、同じ GPU で描くためです。`external = true` のアプリも、包んだものをモジュールのパッケージに重ねます。
- Anki は包めないので、セッションの `DRI_PRIME` に従います。`gpu = "compositor"` のアプリから起動したときだけ、Niri の GPU で描きます。
- 端末（kitty）は包みません。環境変数は子のプロセスに伝わるので、端末から起動したアプリまで同じ GPU に固定されるためです。
- ビルドの検査が見るのは、ホームに入るパッケージと、そのパッケージの中身だけです。`environment.systemPackages` のアプリと、FHS 環境で包まれた Chromium 系のアプリ（ONLYOFFICE と Zoom の CEF など）は見つけられません。これらは、動いているプロセスを調べる `gui-gpu-audit` が見つけます。

## デスクトップの設定

Niri のキー操作、バー、通知、ランチャーの変更と反映方法は [Niri](niri.md) を参照してください。

ログイン時にアプリを起動するのは、[前回のウィンドウ配置の復元](niri.md#次のログインでウィンドウを復元する)だけです。アプリごとの自動起動の設定はありません。
