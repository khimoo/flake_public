# PLaMo Lens

画面、文章、画像を、手元の PLaMo 3 Translate で訳します。画像の中の文字も読みます。niri で使います。

## 画面を訳す

1. `plamo-lens` を起動すると、画面が止まって暗くなります。
2. 訳したい範囲をドラッグします。`Esc` か右クリックでやめられます。
3. 選んだ範囲がウィンドウで開き、英語が段落ごとに日本語に替わります。

訳している途中でも、次の範囲を選べます。訳は選んだ順に進みます。

## 貼り付けて訳す

1. `plamo-paste` を起動すると、空のウィンドウが開きます。開いたまま使い続けられます。
2. 文章か画像をコピーして、ウィンドウで `Ctrl+V` を押します。
3. 次に貼り付けると、前の内容と入れ替わります。前の翻訳が途中なら、そこでやめます。

「英→日」のボタンを押すと「日→英」に替わり、今の内容も訳し直します。文章の訳は、選んで `Ctrl+C` でコピーできます。

## 共通の操作

`Space` か「原文」のボタンを押している間は、原文に戻ります。ボタンは、ポインタをウィンドウに置くと出ます。

手書きの小さい文字は、読み間違えることがあります。画像の縦書きの文字は訳しません。

## 前提

[PLaMo Translate](../plamo-translate/README.md#前提) と同じ `llama-server` を2つ使います。サーバの選び方も同じです。

ウィンドウの app-id は `plamo-lens` と `plamo-paste` です。niri の設定で、キーとウィンドウの開き方を決めます。

```kdl
binds {
    Mod+T repeat=false { spawn "plamo-lens"; }
}

window-rule {
    match app-id="^plamo-lens$"
    open-floating true
    open-focused false
}
```

## 入れる

```sh
nix-build -E 'with import <nixpkgs> { }; callPackage ./. { plamo-translate = import /path/to/plamo-translate.nix; }'
```

`/path/to/plamo-translate.nix` は、[PLaMo Translate を入れる](../plamo-translate/README.md#入れる)ときの式を書いたファイルです。ビルドはテストも実行します。

## テスト

Python 3.11 以上で、このディレクトリから実行します。

```sh
python3 -m unittest discover -s tests
```
