# デフォルトアプリケーション設定

使い方: [GUI アプリの管理](../howtouse/gui-apps.md)

## ブラウザとリンクの振り分け

既定ブラウザは [web_browsing.nix](../../props/browser/web_browsing.nix) で選びます。HTML を開くアプリと、HTTP/HTTPS のリンクを最後に開くブラウザをここで合わせるためです。Zen と Firefox は、[zen_browser.nix](../../props/browser/zen_browser.nix) と [firefox.nix](../../props/browser/firefox.nix) の `command` と `desktop` で選べます。

[teams_dispatcher.home.nix](../../props/browser/teams_dispatcher.home.nix) は、Teams のリンクを Junction へ、その他のリンクを既定ブラウザへ渡します。Teams のアカウントは Junction で選ぶため、HTTP/HTTPS の既定アプリはブラウザではなくディスパッチャになります。ディスパッチャが選ばれたことは `local.web_browsing.http_desktop` で伝え、MIME の設定は `web_browsing` がまとめて出します。複数のアプリを同じスキームの既定として登録することを防ぐためです。

`web_browsing` だけを選んだ場合は、HTTP/HTTPS も直接ブラウザへ渡します。Firefox は既定ブラウザでなくなっても、Zen と並べて使えるように入れたままにします（ユーザーの選択）。両方の拡張機能と pref の管理は [ブラウザ](../howtouse/browsers.md) にまとめています。

Zen の flake は、ホストと同じ `nixpkgs` 入力を参照します。別系統の GUI ライブラリを重ねずに使うためです。採用した上流リビジョン [a7cac935 のパッケージ定義](https://github.com/0xc000022070/zen-browser-flake/blob/a7cac935fd58b6f177d2412ea00c566ed4f0abab/package.nix) は、nixpkgs に FFmpeg 9 があればそれを使い、なければ FFmpeg 8 を使います。26.11 には FFmpeg 9 があります。

## ブラウザ以外の関連付け

[gui_apps.home.nix](../../props/gui/gui_apps.home.nix) は、アプリの `mime` から `xdg.mimeApps.defaultApplications` を作ります。アプリの追加と関連付けの追加を同じエントリで行えるためです。同じ MIME を複数のエントリに書くと、どのアプリで開くか決まらないので評価が止まります。

Discord・Slack・Spotify・Zoom の URL スキームも、各エントリの `mime` に書きます。portal 経由のスキーム解決を確実にするための指定です（[理由](./xdg-scheme-workaround.md)）。Obsidian のスキームは [obsidian.home.nix](../../props/notes/obsidian.home.nix) が担当し、利用目的 `grow_notes` か `write_documents` の右辺から `obsidian` が入った場合だけ登録します。

## 自動起動と常駐の扱い

ログイン時に GUI アプリを起動するのは、前回のウィンドウ配置を戻す [niri-session-restore](niri.md#ウィンドウの配置を保存して戻す) だけです。前回開いていたアプリが次のログインでも開くので、アプリごとに自動起動を書く必要がありません。

- **やめた方式（XDG Autostart）**: 単一インスタンスのアプリは、後から起動した側が先の側に処理を渡して終わります。XDG Autostart と配置の復元が同じアプリを起動しないよう、除外の一覧を手で合わせる必要がありました。前回閉じたアプリも毎回起動しました。
- **却下した案（`systemd.user.services`）**: `WantedBy = ["graphical-session.target"]` のユーザーサービスにすると、Home Manager（`release-26.11` / `sd-switch` 0.6.4）の activation が `nixos-rebuild switch` のたびに介入し、手動で閉じていたアプリの再起動やパッケージ更新時の再起動で作業画面にウィンドウが割り込みます。
