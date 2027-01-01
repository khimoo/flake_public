audio_controls(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./audio_controls.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./audio_controls.nixos.nix
  ```,
  pipewire(m), niri_config(m, u)
}
blueman_applet(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./blueman_applet.home.nix
  ```,
  bluetooth(m), niri_config(m, u),
  nixos.services.blueman.enable(m) = true
}
cosmic_files(m, u) <= {
  gui_apps(m, u), fonts(m, u),
  home.unsafe(m, u) ```nix
    import ./cosmic_files.home.nix
  ```,
  # フォルダーを開く既定のアプリ（xdg-open、ハブの Files）にする。
  # ブラウザの「フォルダーを開く」は org.freedesktop.FileManager1 を探し、無ければ親フォルダーをこの既定のアプリで開く。
  # FileManager1 を持つ cosmic-files-applet はデスクトップアイコンも描くので登録しない（開いたファイルは選択されない）。
  home.local.gui_apps.cosmic_files.pkg(m, u) = pkgs.cosmic-files,
  home.local.gui_apps.cosmic_files.gpu(m, u) = "main",
  home.local.gui_apps.cosmic_files.desktop(m, u) = "com.system76.CosmicFiles.desktop",
  home.local.gui_apps.cosmic_files.mime(m, u) = ["inode/directory"]
}
desktop(m, u) <= {
  desktop_system(m),
  cosmic_files(m, u),
  niri_config(m, u),
  niri_capture(m, u),
  niri_draft(m, u),
  niri_overlay(m, u),
  swaylock(m, u),
  swayidle(m, u),
  nm_applet(m, u),
  blueman_applet(m, u),
  audio_controls(m, u),
  swaybg(m, u),
  display_layout(m, u),
  desktop_appearance(m, u)
}
desktop_appearance(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./desktop_appearance.home.nix
  ```,
  gui(m, u),
  home.dconf.enable(m, u) = true,
  home.gtk.enable(m, u) = true,
  home.gtk.colorScheme(m, u) = "dark"
}
desktop_system(m) <= {
  nixos.unsafe(m) ```nix
    import ./desktop.nixos.nix
  ```,
  system_fonts(m),
  greetd(m),
  keyd(m),
  pkgs.gparted in nixos.environment.systemPackages(m)
}
display_layout(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./display_layout.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./display_layout.nixos.nix
  ```,
  dotfiles_mode(m, u),
  home.dconf.enable(m, u) = true
}
greetd(m) <= {
  nixos.unsafe(m) ```nix
    import ./greetd.nixos.nix
  ```,
  niri(m),
  nixos.services.greetd.enable(m) = true,
  nixos.services.greetd.useTextGreeter(m) = true,
  nixos.console.useXkbConfig(m) = true
}
nm_applet(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nm_applet.home.nix
  ```,
  network_manager(m), niri_config(m, u),
  pkgs.networkmanagerapplet in nixos.environment.systemPackages(m)
}
personal_desktop(m, u) <= {
  gui(m, u),
  japanese_input(m, u),
  desktop(m, u),
  niri_japanese_input(m, u),
  twindesk(m, u)
}
restore_desktop_session(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./restore_desktop_session.home.nix
  ```,
  niri(m)
}
stay_awake(m, u) <= {
  # 自分用サーバとして、いつでも接続できるよう眠らない。外出先から起こす手段がないため、セッション内で自動 suspend させない。
  # ログイン画面（greetd + tuigreet）は無操作でも suspend しないので、ログイン画面の設定は要らない。
  # 画面のロックと消灯は残し、swayidle の自動 suspend だけを外す。
  nixos.local.swayidle.disable_suspend(m) = true,
  swayidle(m, u)
}
swaybg(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./swaybg.home.nix
  ```,
  niri_config(m, u),
  pkgs.swaybg in nixos.environment.systemPackages(m)
}
swayidle(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./swayidle.nixos.nix
  ```,
  swaylock(m, u)
}
swaylock(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./swaylock.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./swaylock.nixos.nix
  ```,
  niri_config(m, u),
  pkgs.swaylock in nixos.environment.systemPackages(m)
}
terminal_exec(m) <= {
  # 端末を開くときに使う端末を1か所で決める。
  # xdg-terminal-exec（freedesktop に提案中の Default Terminal Execution Specification の実装）が
  # /etc/xdg/xdg-terminals.list に並べた端末を開く。Niri の Mod+Return と、Quickshell ハブが
  # .desktop の Terminal=true のアプリ（yazi・btop など）を起動するときに、これを呼ぶ。
  # 端末を替えるときは、この規則のパッケージと desktop ファイル名だけを直す。
  # Home Manager を使わないユーザー（mase）も同じ端末を開けるよう、システムに入れる。
  # kitty の設定（フォント・kitten）は kitty.home.nix が Home Manager のユーザーにだけ置く。
  nixos.xdg.terminal-exec.settings.default(m) = ["kitty.desktop"],
  nixos.xdg.terminal-exec.enable(m) = true,
  pkgs.kitty in nixos.environment.systemPackages(m)
}
