# Linux と Wine で日本語の字体を使う

## Linux

設定を反映してアプリを再起動する。[Fontconfig の除外対象](../../props/gui/fonts.nix)から日本語版が外れていることを「骨」で確認する。

```sh
fc-match 'sans-serif:lang=ja:charset=9aa8'
fc-list -f '%{family[0]}\n' | sort -u | grep -E 'IBM Plex Sans |CJK '
```

一覧には IBM Plex Sans と Noto CJK の JP が残り、SC・TC・HK は出ない。中国語固有の文字が欠ける場合は、必要な書体を `excludedFamilies` から外して再度反映する。

## Wine

[利用目的](../../hosts/purposes.dsl)で `wine` を選んだユーザーは、通常どおり `wine アプリ.exe` で起動する。既定の prefix は `~/.wine`。別の prefix やアプリ専用の Wine を使う場合は、起動コマンドを次のように設定する。

```sh
WINEPREFIX="$HOME/.wine-app" wine アプリ.exe
WINEPREFIX="$HOME/.wine-app" wine-ja-run /path/to/wine アプリ.exe
```

[起動コマンド](../../props/gui/wine-ja.nix)を経由せずに独自の Wine を直接呼ぶアプリには適用されない。

## Steam

Steam を再起動し、Steam の「設定」から「互換性」を開いて既定の互換ツールに **GE-Proton** を選ぶ。個別に互換ツールを指定しているゲームでは、ゲームのプロパティで GE-Proton を選ぶ。

[共通設定](../../props/media/proton.home.nix)は GE-Proton の protonfixes を使う。公式 Proton を使い続けるゲームは、一度起動して終了した後、次の `APPID` をゲームの ID に置き換えて実行する。

```sh
protontricks -l
protontricks -c "$(command -v wine-ja-fonts)" APPID
```

## Heroic（Epic Games Store）

既定で GE-Proton を使うので、設定は要らない。別の Wine や Proton を選んだゲームは、Heroic のゲームの設定で **GE-Proton** に戻す。

## 確認と復旧

[初期設定](../../props/gui/wine-ja-fonts.py)は初回起動時に IPA フォントをコピーし、未設定の代替フォント名をレジストリに追加する。既存の prefix も対象になる。設定を元に戻したい場合に備えて、初回起動前に prefix をバックアップする。Nix の世代を戻しても prefix の変更は残る。

設定が完了すると prefix 内の `drive_c/windows/Fonts/.wine-ja-fonts` が作られる。再設定するにはアプリを終了し、このファイルだけを削除して再起動する。独自のフォントを使うアプリではアプリ内の設定も確認する。
