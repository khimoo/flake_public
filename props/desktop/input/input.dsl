ime_toggle_key(m) <= {
  # 左 Alt+Space で日本語 ⇔ 英数を切り替える（Meltype）。
  # US 配列の XKB には 半角/全角 の keysym が無い。
  # また 1.7.1 の本体は、修飾キーなしの切り替えキーに 半角/全角 しか登録できない（「かな」を config.json に書いても外される）。
  # そこで keyd で左 Alt+Space を単体の「かな」（Hiragana_Katakana）に変え、アドオンが「かな」を 半角/全角 として扱う
  # （meltype/kana-as-hankaku.patch）。Meltype の設定は要らない。
  nixos.services.keyd.keyboards.default.settings.alt.space(m) = "katakanahiragana",
  keyd(m)
}
japanese_input(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./japanese_input.home.nix
  ```,
  gui(m, u),
  home.i18n.inputMethod.type(m, u) = "fcitx5",
  home.i18n.inputMethod.enable(m, u) = true,
  home.i18n.inputMethod.fcitx5.waylandFrontend(m, u) = true
}
japanese_input_wslg(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./japanese_input_wslg.home.nix
  ```,
  account.linger(m, u) = true,
  japanese_input(m, u),
  home.systemd.user.services.fcitx5-daemon.Service.Restart(m, u) = "always",
  home.systemd.user.services.fcitx5-daemon.Service.RestartSec(m, u) = 3
}
twindesk(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./twindesk.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./twindesk.nixos.nix
  ```,
  gui_apps(m, u), keyd(m), gui(m, u), bluetooth(m),
  nixos.programs.twindesk.enable(m) = true,
  nixos.programs.twindesk.user(m) = u,
  # TwinDesk の仮想入力デバイス（linux-helper/src/wl.c）を keyd が掴むと、
  # 注入したクリックが keyd virtual pointer から再出力され、TwinDesk 自身がローカルクリック
  # （takeBack）と誤認して遠隔操作を終了してしまう（キー入力も二重変換になる）ため除外する。
  "-1209:7d01" in nixos.services.keyd.keyboards.default.ids(m),
  "-1209:7d02" in nixos.services.keyd.keyboards.default.ids(m)
}
