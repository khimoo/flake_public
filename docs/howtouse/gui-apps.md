# GUI アプリの管理

設計: [構成の境界](../architecture/configuration.md) / [デフォルトアプリ](../architecture/default-apps.md)
実装のエントリポイント: [gui_apps.home.nix](../../props/gui/gui_apps.home.nix) / [web_browsing.nix](../../props/browser/web_browsing.nix)

## 追加・削除の手順と場所

アプリはユーザーの利用目的ごとに選びます。ホストのファイル（`hosts/<ホスト>/default.nix`）のユーザーの `purposes` に、`web_procedures`（`requires` の `web_browsing` が Zen を既定ブラウザにし、Firefox、Brave、Google Chrome も入れる）、`draw`（`requires` の `inkscape`）、`work_ss`（`requires` の `teams_dispatcher`）などを挙げます（[purpose-config.md](./purpose-config.md)）。無効にするにはユーザーの `purposes` から対応する利用目的を外します。kitty とフォントは [gui.home.nix](../../props/gui/gui.home.nix) が担当します。`gui`、`desktop`、`japanese_input` はハードウェアプロファイルの `requires` で選び、無効にする場合もハードウェアプロファイルの `requires` から外します。

規則の右辺に `gui_apps` を含め、Home Manager のモジュールから `local.gui_apps.<機能名>` にアプリを追加します。[gui_apps.home.nix](../../props/gui/gui_apps.home.nix) がパッケージ、Wayland 起動設定、自動起動、MIME タイプの関連付けをまとめます。[資料を読む設定](../../props/notes/read_materials.home.nix) では次のように PDF を開くアプリを指定します。

```nix
local.gui_apps.read_materials = [
  {
    pkg = pkgs.zathura;
    desktop = "org.pwmt.zathura-pdf-mupdf.desktop";
    mime = [ "application/pdf" ];
  }
];
```

zathura は形式ごとに別の .desktop（`org.pwmt.zathura-pdf-mupdf.desktop`、`org.pwmt.zathura-djvu.desktop` など）を持つため、同じパッケージを形式ごとのエントリに分けて書きます。

エントリを削除すると、エントリから自動生成される設定もすべて削除されます。ただし、独立して定義されている外部設定への参照関係は別途確認してください。Firefox やターミナルエミュレータは専用のモジュールが担当します。また、Discord、Spotify、Zoom などの URL スキームも各エントリの `mime` で指定します。.desktop の名前や実行ファイルの名前は コンポーネント定義からは調べられないので、`desktop`、`bin`、`name` に書きます。Wayland 起動と自動起動は、それぞれ `wayland = true` と `autostart = true` で指定します。Obsidian の導入とスキーム登録についてはコンポーネント [memex.home.nix](../../props/notes/memex.home.nix) と [obsidian.home.nix](../../props/notes/obsidian.home.nix) で管理します。パッケージと上の生成設定だけで足りるアプリは、`gui_apps` に寄与するだけのコンポーネントにします（例: [zoom.home.nix](../../props/gui/zoom.home.nix)）。それ以外の設定も持つ GUI アプリのコンポーネント（例: [inkscape.home.nix](../../props/media/inkscape.home.nix)、[media.dsl](../../props/media/media.dsl)）は、`requires` に `gui` を挙げます。どちらも、アプリを使う利用目的のコンポーネントの `requires` から参照します。

## 既定ブラウザの変更と更新

[web_browsing.nix](../../props/browser/web_browsing.nix) と [Home Manager の設定](../../props/browser/web_browsing.home.nix) が参照するブラウザと、対応する DSL の依存先を合わせて変更します。通常のリンクと HTML の関連付けが一緒に変わり、Teams のリンクは引き続き Junction へ渡されます。

Zen 本体は [zen_browser.nix](../../props/browser/zen_browser.nix) で、[zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake) の Home Manager モジュールを使って導入します。Beta 版を使い、バージョンは `flake.lock` で固定しています。更新は `nix flake update zen-browser` を実行し、[検証ガイド](validation.md) に従って確認します。設定の反映方法は [README](../../README.md) を参照してください。

Firefox と Zen の拡張機能、pref、同期の分担は [ブラウザ](./browsers.md) にまとめています。

## デスクトップの設定

Niri のキー操作、バー、通知、ランチャーの変更と反映方法は [Niri](niri.md) を参照してください。Slack は `gui_apps` ではなく、[オーバーレイ](overlay.md)が起動します。

`autostart = true` のアプリは `~/.config/autostart/` に配置され、Niri が起動する `xdg-desktop-autostart.target` でセッション開始時に 1 回だけ起動します（`nixos-rebuild switch` 時の再起動対象にはなりません）。変更した自動起動の動作は再ログインで確認します。
