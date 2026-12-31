# Niri を使う

設計: [Niri のセッション](../architecture/niri.md)
関連: [GUI アプリ](gui-apps.md) / [キーの変換](keyboard-layers.md) / [外出先からの GUI 利用](tailscale.md)

パッケージのビルドと生成 KDL の構文は確認済みです。固定した Niri の実機での動作は未確認です。

## ログインと操作

ログイン画面（tuigreet）でユーザー名とパスワードを入れると、Niri のセッションに入ります。前回のユーザー名は入力済みです。ログインすると Secret Service（oo7）の鍵束が解錠されます。SSH の鍵は、ssh が初めて使ったときに OpenSSH の ssh-agent へ自動で入ります（`AddKeysToAgent yes`）。`Mod` は Super キーです。

| キー | 操作 |
|---|---|
| `Mod+Return` | 端末（kitty）を開く。開く端末は [terminal_exec.nixos.nix](../../props/desktop/terminal_exec.nixos.nix) が `xdg-terminal-exec` の設定として決める |
| `Mod+G` | 一時 Markdown の下書きをフローティングの [ng](neovim/ng.md) で開く（`:wq` でクリップボードへコピー、[niri_draft.home.nix](../../props/desktop/niri/niri_draft.home.nix)） |
| `Super` 単押し | [オーバーレイ](overlay.md)を開閉する。閉じているときは開いて Hub にフォーカスする。開いているときは通常のワークスペースへ戻る |
| `Mod+D` | [オーバーレイ](overlay.md)と通常のワークスペースを切り替える |
| `Mod+Shift+D` | フォーカス中のウィンドウをオーバーレイと通常のワークスペースの間で移す |
| `Mod+H/J/K/L` | モニター内のフォーカスを動かす（左右＝列、上下＝列内ウィンドウ / ワークスペース） |
| `Mod+Shift+H/J/K/L` | モニター内でウィンドウ・列を動かす（左右＝列の並び替え、上下＝列内移動 / ワークスペース移動） |
| `Mod+Ctrl+H/J/K/L` | モニター間でフォーカスを動かす |
| `Mod+Ctrl+Shift+H/J/K/L` | モニター間でウィンドウを運ぶ |
| `Mod+O` | Overview を切り替える |
| `Mod+R` / `Mod+Shift+R` / `Mod+C` | 列幅のプリセット切替 / ウィンドウ高さのプリセット切替 / 列を中央寄せ |
| `Mod+Minus` / `Mod+Equal` | 列幅を -10% / +10% 調整する |
| `Mod+Shift+Minus` / `Mod+Shift+Equal` | ウィンドウ高さを -10% / +10% 調整する |
| `Mod+F` / `Mod+Shift+F` | 列の最大化 / 全画面を切り替える |
| `Mod+[` / `Mod+]` / `Mod+W` | 左/右の列へ縦積み・追い出し / 列のタブ表示切替 |
| `Mod+V` / `Mod+Alt+V` | フローティング切替 / タイルとフローティング間のフォーカス移動 |
| `Mod+S` | [撮影パネル](#撮影パネル)を開く。選択中はキャンセル、録画中は停止 |
| `Print` / `Ctrl+Print` / `Alt+Print` | Niri 標準の範囲 / 画面全体 / ウィンドウ撮影 |
| `Mod+Alt+L` | 画面をロックする |
| `Mod+Escape` | アプリによるショートカットの抑止を切り替える |
| `Mod+Shift+Slash` | キー操作の一覧を開く |

## 撮影パネル

`Super+S` で開き、ドラッグで範囲、クリックでウィンドウ、`Enter` でポインターのある画面全体を撮ります。`Esc` で中止します。

- **撮影**では PNG をクリップボードにコピーし、画像フォルダーの `Screenshots` に保存します。
- **編集**では Satty で矢印やぼかしを入れ、`Enter` で保存とコピーをします。ウィンドウをクリックして撮ると、Niri が編集前の画像もクリップボードに入れます。機密情報を隠す場合はドラッグで範囲を指定してください。
- **録画**では、必要に応じて「PC 音」と「マイク」をオンにしてから撮影対象を指定します。ウィンドウを選ぶと移動に追従します。`Super+S` または右上の停止ボタンで終了し、動画フォルダーの `Screencasts` に MKV を保存します。

## ハブ

常駐バーは置かず、普段は作業ウィンドウだけを表示します。`Super` 単押し（Niri のリリースバインド）で開く[オーバーレイ](overlay.md)に、2 カラムのスタートメニューがウィンドウとして置かれ、`Tab` / `Shift+Tab` で画面上の全ボタン・スライダーへフォーカス移動できます（タブバーにフォーカスがある状態で `←` / `→` により `All` / `Windows` / `Files` / `Clipboard` / `Vault` / `Notify` を切替）。左カラムではプレフィックス（`@` Vault / `/` Files / `:` Clipboard / `?` Zen Browser Web 検索 / `=` 電卓）、右カラムでは時計・電池・ワークスペース・ディスプレイ配置・音量・明るさ・システムトレイ（`nm-applet` / `blueman-applet` / TwinDesk 等）・電源ボタン（ロック以外は 2 回クリック確認）を操作します。Bitwarden（`Vault`）の `~/.config/rbw/config.json` は `secrets/secrets.yaml` の `rbw_config` から `switch` 時に復号配置されるため、新しいマシンでは初回のみ `rbw register`（Bitwarden Web Vault の API キー登録）と `rbw sync` を実行してください。`Files` は `~/.config/user-dirs.dirs` に登録されたホーム配下のフォルダ（デスクトップ・ダウンロード・ドキュメント・画像など）だけを検索し、ホーム直下やその他のフォルダは対象にしません。選んだフォルダーは COSMIC Files で開きます。`.desktop` に追加操作（`Actions=`）があるアプリは、検索すると「Windows: シャットダウン」のように操作も候補に出ます。`.desktop` に `Terminal=true` と書かれたアプリ（yazi・btop など）は、`xdg-terminal-exec` が開く端末（kitty）の中で起動します。

右カラムのワークスペース一覧は、オーバーレイを開いたときに更新します。開いているウィンドウは `Windows` タブか `All` の文字検索で、クリップボード履歴は `Clipboard` タブか `:` で、必要になったときに読み込みます。

## 次のログインでウィンドウを復元する

[restore_desktop_session](../../props/desktop/restore_desktop_session.home.nix) を選んだホストでは、ローカルの Niri にログインすると `niri-session-restore.service` が前回のウィンドウ配置を戻します。
通常のワークスペースとオーバーレイの両方で、どのモニターのどのワークスペースか、列の順、列の中の縦の順、タブ表示、幅と高さ、フローティングを戻します。
アプリは、足りない数だけインストール済みの `.desktop` の `Exec=` で起動します。Hub と Bitwarden などは起動せず、開いたときに元の位置へ戻すだけです。
ブラウザーのタブや端末で実行中のコマンドは戻りません。

ログイン中はウィンドウやワークスペースが変わるたびに、2秒落ち着いてから `${XDG_STATE_HOME:-$HOME/.local/state}/niri-session/session.json` に保存します。
配置は有効なモニターの組ごとに別々に保存します。kanshi で1画面と2画面を切り替えると、それぞれの組で最後に保存した配置を使います。
開いているアプリと、通常のワークスペースとオーバーレイのどちらにあるかは、すべての組で共通です。前回と違うモニターでログインしても同じアプリが開き、元の組に戻すとオーバーレイは元の配置に戻ります。
ログイン中に組が変わったときは、オーバーレイだけをその組の配置に並べ直し、通常のワークスペースは Niri が元のモニターへ戻すのに任せます。初めて使う組では並べ直さず、そのときの配置を保存します。
いまの配置をすぐ保存するときは `niri-session-restore save`、保存した配置に並べ直すときは `niri-session-restore restore` を実行します。

`journalctl --user -b -u niri-session-restore.service` で復元のログを確認できます。起動に失敗したアプリの記録は残り、次のログインでもう一度起動します。この記録を消すときや前回の配置を破棄するときは、`systemctl --user stop niri-session-restore.service` で保存を止めてから `session.json` を削除します。

## 設定を変更する

[ホームの config.kdl](../../props/desktop/niri/config.kdl) と [Quickshell ハブの QML](../../props/desktop/panels/hub/) は、既定で Nix store を参照します。オーバーレイの設定は [オーバーレイを使う](overlay.md#設定を変更する) を参照します。rebuild なしで編集・反映したいときは、スタートメニュー右カラムの [Dev モード](dotfiles-mode.md)（または `dotfiles-mode toggle niri` / `dotfiles-mode toggle quickshell`）を ON にしてローカル checkout へ切り替えます。まず `niri validate` でエラーを調べ、必要なら `niri msg action load-config-file` で現在の設定を再読み込みします。`switch` や `flake-deploy` を実行すると自動的に Nix store へ戻ります。

XKB・環境変数・各機能コンポーネントの寄与（Quickshell ハブ、画面ロック、音量・明るさ、2-in-1 画面回転など）は [niri_config.home.nix](../../props/desktop/niri/niri_config.home.nix) が `~/.config/niri/generated.kdl` に生成します。これらを変更する場合は対応するコンポーネントを編集し、リモートで検証してから構成を適用します。`~/.config/niri/generated.kdl` 自体は編集しません。

Niri の設定ファイルは Home Manager 側で管理します（`/etc/niri/` のシステム既定は置きません）。別ユーザーで Niri を使う場合は、そのユーザーの Home Manager 構成を有効にします。

Dev モード ON 中の誤編集は Git で該当ファイルを復元するか、`dotfiles-mode off niri` で Nix store へ戻します。KDL が壊れて画面から直せない場合は、別の TTY または SSH で `dotfiles-mode off niri` または `niri validate` を実行してください。

## ディスプレイ配置を GUI で管理する

普段の切替は、スタートメニュー（`Super` 単押し）右カラムの **「ディスプレイ」** 欄にあるプロファイルボタンをクリック（または `Tab` → `Enter`）するだけで切り替わります（端末からは `kanshi-switch <プロファイル名>`）。選んだプロファイルはログアウトまで保たれ、モニターの再接続や省電力からの復帰でも起動時の既定へ戻りません。

プロファイルの追加・個別編集・削除は、まずスタートメニュー右カラムの [Dev モード](dotfiles-mode.md) で **`kanshi` を ON** にしてから、右カラムの **「管理」** ボタン（またはスタートメニューの「ディスプレイ配置の切替 (kanshi)」／端末の `kanshi-switch`）で `fuzzel` ランチャーを開いて行います（OFF のままでも既存プロファイルの切替は可能です）：

- **新規プロファイルを作成（`kanshi-switch --create`）**: プロファイル名を入力すると `wdisplays` が開きます。画面の ON/OFF・配置・倍率を調整して **Apply** し、`wdisplays` を閉じると [props/desktop/kanshi/config](../../props/desktop/kanshi/config) に名前付き `profile` として追記され、自動で再読み込み・切替されます。
- **起動時の既定を変更（`kanshi-switch --set-default`）**: 選んだプロファイルを `kanshi/config` の先頭へ移動し、ログイン・再起動時の既定にします（複数プロファイルがあるとき、既定のボタンには `★` が付きます）。
- **既存プロファイルを編集（`kanshi-switch --edit`）**: 対象プロファイルを選んで `wdisplays` で調整し、**Apply** → ウィンドウを閉じると、そのプロファイルのブロックだけを差し替えます（同じモニター構成で複数パターンがある場合でも他のプロファイルを壊しません）。
- **プロファイルを削除（`kanshi-switch --delete`）**: 選択したプロファイルを `kanshi/config` から削除し、再読み込みします。
- **一時調整・保存なし（`wdisplays --no-kanshi`）**: 設定ファイルを変更せずにその場だけ試します。

運用上の注意点：

- GUI で作成・編集・削除した差分は `git diff props/desktop/kanshi/config` で確認し、確定したらコミットします。コミット後に他ホストで `pull` / `switch` すると、同じ設定が共有されます（`mase` 向けの `/etc/kanshi/config` にも次の `switch` で反映されます）。
- 同じモニター構成のプロファイルが複数ある場合、ファイル内で**一番上にあるもの**がログイン・再起動時の既定になります（セッション中に切り替えた場合は、ログアウトまで選んだプロファイルが再接続時も優先されます）。
- GUI で誤った変更を保存した場合は `git checkout -- props/desktop/kanshi/config` で戻し、`kanshi-switch --reload`（またはランチャーの「再読み込み」）を実行します。
- [個人の config.kdl](../../props/desktop/niri/config.kdl) に同じ出力の `output` ブロック（例: `output "eDP-1"`）があると起動時・リロード時に `kanshi` と競合する可能性があるため、該当出力を `kanshi` 側へ移したら `config.kdl` 側の重複記述は整理してください。

## 適用後に確認する

```sh
niri validate
niri msg outputs
niri msg windows
systemctl --user status niri.service quickshell-overlay-hub.service cliphist-watch.service swayidle.service kanshi.service
journalctl --user -b -u niri.service -u quickshell-overlay-hub.service -u cliphist-watch.service -u swayidle.service -u kanshi.service
```

ログイン・ログアウトし、端末、スタートメニュー（`Super` 単押し・各タブ・`@` Bitwarden・`=` 電卓・`?` Web 検索）、通知ポップアップとクリック移動、トレイ、画面ロックと解錠、polkit 認証（soteria）、ファイル選択ダイアログと画面共有（COSMIC の portal）、COSMIC Files、Xwayland アプリを確認します。

spin713 ではタッチとペンの座標、回転、タブレットモード、ふた、明るさ・音量キー、サスペンドと復帰を確認します。`internal_output` の接続名は `niri msg outputs` と照合してください。自動回転のオン・オフはスタートメニューの「自動回転の切替」、自動回転をオフにしつつ時計回りに 90° 回転する操作は `Alt+更新キー`（`niri-rotate cw`）を使います。kitty の全画面透過、ブラウザの認証リダイレクト、画面共有、Windows VM の資格情報も実機未確認です。

Super の操作は次の順に確認します。

1. `Super` を単押しし、オーバーレイが開いて Hub にフォーカスが移ることを確かめます。もう一度押し、閉じることを確かめます。
2. `Super` を押したまま `H` を押して離し、オーバーレイが開かないことを確かめます。
3. Windows VM にフォーカスして `Super` を単押しし、ホストのオーバーレイが開くことを確かめます。
4. Windows VM で右 Alt を単押ししてから `Super` を単押しし、Windows のスタートメニューが開くことを確かめます。
