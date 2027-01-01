# Linux と Wine で日本語の字体を使う

## Linux

設定を反映してアプリを再起動する。「骨」の書体と、中国語の書体が無いことを確認する。

```sh
fc-match 'sans-serif:lang=ja:charset=9aa8'   # IBM Plex Sans JP
fc-match 'serif:lang=ja:charset=9aa8'        # IPAex明朝
fc-list -f '%{family[0]}\n' | sort -u | grep -E ' (SC|TC|HK)$| CJK '   # 何も出ない
```

中国語だけで使う漢字は、Fontconfig を使うアプリでは粗い Unifont で表示される。ONLYOFFICE には、この漢字とハングルの字形が無い。

書体を変えるときは [gui.dsl](../../props/gui/gui.dsl) の並びと [fonts.nix](../../props/gui/fonts.nix) のパッケージを変える。ONLYOFFICE で使える日本語のフォントは [onlyoffice.home.nix](../../props/gui/onlyoffice.home.nix) に入れたものだけなので、ここにも足す。

システムのビルドが `contains the following disallowed paths` で止まったら、中国語の書体を含むパッケージが依存に入っている。エラーに出たパスを参照しているものを調べ、そのパッケージを外すか差し替える。古い世代が参照しているものも一緒に出る。

```sh
nix-store --query --referrers /nix/store/エラーに出たパス
```

## Wine

[利用目的](../../hosts/purposes.dsl)で `wine` を選んだユーザーは、通常どおり `wine アプリ.exe` で起動する。既定の prefix は `~/.wine`。別の prefix やアプリ専用の Wine を使う場合は、起動コマンドを次のように設定する。

```sh
WINEPREFIX="$HOME/.wine-app" wine アプリ.exe
WINEPREFIX="$HOME/.wine-app" wine-ja-run /path/to/wine アプリ.exe
```

[起動コマンド](../../props/gui/wine-ja.nix)を経由せずに独自の Wine を直接呼ぶアプリには適用されない。

## Steam

既定の互換ツールは **GE-Proton** で、[games.dsl](../../props/media/games.dsl) の `steam` が決める。Steam の画面で変えても、PC の次の起動か世代の切り替えの後に GE-Proton へ戻る。Steam は終了するときに設定ファイルを書き戻すので、起動中は書き換えず、終了してから書き換える。

次のゲームは既定を使わない。ゲームのプロパティの「互換性」で GE-Proton を選ぶ。

- Valve が互換ツールを決めているゲーム。Valve の指定は既定より優先される。
- 個別に互換ツールを指定しているゲーム。

新しい PC では、Steam に一度サインインして終了した後、次のコマンドで既定を書き込む。

```sh
systemctl --user start steam-config-patcher
journalctl --user -u steam-config-patcher -n 5   # wrote config.vdf
```

この GE-Proton は、[中国語の書体を除いたもの](../../props/media/proton-ge.nix)である。[共通設定](../../props/media/proton.home.nix)は GE-Proton の protonfixes を使い、日本語フォントを設定する。

公式 Proton には中国語の書体が残るので、DirectWrite で文字を描くゲームの漢字は中国語の字体になりうる。公式 Proton を使い続けるゲームは、一度起動して終了した後、次の `APPID` をゲームの ID に置き換えて実行する。

```sh
protontricks -l
protontricks -c "$(command -v wine-ja-fonts)" APPID
```

## Heroic（Epic Games Store）

既定で GE-Proton を使うので、設定は要らない。別の Wine や Proton を選んだゲームは、Heroic のゲームの設定で **GE-Proton** に戻す。

## 確認と復旧

[初期設定](../../props/gui/wine-ja-fonts.py)は初回起動時に IPA フォントをコピーし、未設定の代替フォント名をレジストリに追加する。既存の prefix も対象になる。設定を元に戻したい場合に備えて、初回起動前に prefix をバックアップする。Nix の世代を戻しても prefix の変更は残る。

設定が完了すると prefix 内の `drive_c/windows/Fonts/.wine-ja-fonts` が作られる。再設定するにはアプリを終了し、このファイルだけを削除して再起動する。独自のフォントを使うアプリではアプリ内の設定も確認する。ゲームのファイルに入っているフォントは、この設定では変わらない。

GE-Proton の更新で `proton-ge-without-chinese-fonts` のビルドが `rm: cannot remove` で止まったら、除くファイルの名前が変わっている。新しい GE-Proton の `files/share/fonts` と `files/share/wine/fonts` を見て、[proton-ge.nix](../../props/media/proton-ge.nix) と [wine-ja-fonts.py](../../props/gui/wine-ja-fonts.py) の名前を直す。

## 設計

中国語の書体は、Fontconfig の `rejectfont` で隠さず、ファイルごとインストールしない。フォントのファイルを直接読むアプリは `rejectfont` を無視するためである。

- **COSMIC と Typst**: どちらも fontdb でフォントを読む。fontdb は [`rejectfont` に対応しない方針](https://github.com/RazrFalcon/fontdb/issues/70)である。さらに cosmic-text 0.19.0 はロケールの `ja-JP` を日本語と判定できず、漢字に `Noto Sans CJK SC` を選ぶ。[修正](https://github.com/pop-os/cosmic-text/pull/522)は 2026-10-27 に取り込まれたが、リリースされていない。
- **ONLYOFFICE 10.0.0**: 文字ごとの代わりの書体に、ファイルの小さいもの、同じ大きさなら名前の順で早いものを選ぶ。全地域の Noto CJK では `Noto Sans Mono CJK HK` になる。
- **GE-Proton11-20**: 中国語の書体を `Microsoft YaHei` と `SimSun` の名前で同梱する。Wine の DirectWrite が漢字に `MS Gothic` を選ぶのは、ロケールが `ja` に完全に一致するときだけで、`ja-JP` では `Microsoft YaHei` を選ぶ（[Proton の Wine の表](https://github.com/ValveSoftware/wine/blob/experimental_11.0/dlls/dwrite/analyzer.c)）。Wine は実物のフォントがある名前の置き換えを無視するので、レジストリの設定では避けられない。

`noto-fonts-cjk-sans` を日本語版だけに差し替える overlay は使わない。Poppler がビルド時のテストでこのパッケージを使うので、Krita や Inkscape などもビルドし直しになる。中国語固有の文字やハングルを普段から読むようになったら、Poppler だけを元のフォントに残す overlay に変える。

[gui.dsl](../../props/gui/gui.dsl) の `system_fonts` は、中国語の書体のパッケージがシステムに入るとビルドを止める。ONLYOFFICE のように、ファイルをコピーして同梱するパッケージは見つけられない。
