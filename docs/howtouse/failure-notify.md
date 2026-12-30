# 定期実行の失敗の通知

実装: [failure_notify.nix](../../props/system/failure_notify.nix)

Home Manager で定義したユーザーの定期実行が失敗すると、Niri の通知デーモン（Quickshell ハブ）に通知を送る。
通知のタイトルは「`<ユニット名>` が失敗しました」で、本文に原因を確かめるコマンドが出る。

```bash
journalctl --user -u xsaved-process.service
```

通知は緊急度 critical で送り、Quickshell ハブでは閉じるまで画面に残し、`Notify` タブの履歴にも保持する。履歴の表示や復元は実機で確認する。
同じユニットが失敗を繰り返したときは、通知を増やさず、前の通知を置き換える。

## 対象

Home Manager で定義したユーザーの timer のサービスすべてが対象になる。
[ユーザー単位の検査](../../tests/invariants.nix) で timer を持つサービスの通知設定を確かめる。

timer を足す規則の右辺に `failure_notify` を追加し、Home Manager のサービスに通知先を指定します。[バックアップ](../../props/xsaved/xsaved_backup.home.nix) と同じディレクトリに置く場合の例です。

```nix
{ ... }:
let
  failure_notify = import ../system/failure_notify.nix { };
in
{
  systemd.user.services.example.Unit.OnFailure = failure_notify.on_failure;
}
```

通知用のユニットは `failure_notify` コンポーネントが生成します。

外部の flake が定義するサービス（memex の同期）には、サービスのコンポーネント（[reading_in_memex.home.nix](../../props/notes/reading_in_memex.home.nix)）で足す。

## 確かめる

switch したあと、通知用のユニットを手で起動すると、テストの通知が出る。

```bash
systemctl --user start notify-failure@test.service
```

通知が出ないときは、通知用のユニットのログを見る。

```bash
journalctl --user -u 'notify-failure@*'
```

## 設計

systemd の `OnFailure=` で、失敗したユニットの名前をインスタンス名にして `notify-failure@<ユニット名>.service` を起動し、`notify-send` で通知する。
systemd だけで完結し、各ユニットに足すのは `OnFailure` の 1 行で済む。

同じユニットの通知を置き換えるため、`notify-send --print-id` が返す通知の ID を `$XDG_RUNTIME_DIR/notify-failure/<ユニット名>` に保存し、次の通知で `--replace-id` に渡す。
置き換えないと、memex の同期のように 15 分ごとに動くユニットは、原因が残っている間、15 分ごとに critical の通知を積み重ねる。

代償として、GUI セッションがない間（linger のみで動いている間）の失敗は、通知を受け取る Quickshell ハブがいないため画面に表示されない。このとき通知用のユニットは `ConditionEnvironment=WAYLAND_DISPLAY` で起動を飛ばし、自分は失敗にならない。原因はログで確認する。
失敗したユニットは次に成功するまで `systemctl --user --failed` に残るので、ログイン後にそこで確かめられる。

退けた案:

- `~/.config/systemd/user/service.d/` のドロップインで、すべてのユーザーのサービスに `OnFailure=` を付ける。セッションやアプリのサービスの失敗まで通知され、通知用のユニット自身を除外する設定も要るので退けた。
- メールで通知する。送信の設定と認証情報の管理が増える。普段は GUI セッションを開いたままなので、デスクトップの通知で足りると判断した。
