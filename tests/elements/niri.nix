{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers)
    inputs
    nixosHost
    hasLauncher
    systemAssertionsHold
    ;
  count = needle: text: builtins.length (lib.splitString needle text) - 1;
  etc = host: name: host.environment.etc.${name}.text;
  desktop = inputs.self.nixosConfigurations.nixos-desktop.config;
  desktopUser = desktop.home-manager.users.pomu;
  spin713 = inputs.self.nixosConfigurations.nixos-spin713.config;
  spin713User = spin713.home-manager.users.pomu;
  overlayReleaseBind = "Mod pass-through=false { release { toggle-overlay; }; }";
in
{
  # Niri のデスクトップ一式。Niri の設定は Home Manager 側へ集約し、XKB と keyd の正本を揃えることを確かめる。
  niri-contracts =
    (lib.lazyDerivation {
      derivation = (
        let
          host = nixosHost "test-niri";
          alice = host.home-manager.users.alice;
          hubOnly = (nixosHost "test-niri-hub").home-manager.users.alice;
          generated = alice.xdg.configFile."niri/generated.kdl".text;
          personal = builtins.readFile ../../modules/home-manager/gui/niri/config.kdl;
        in
        assert systemAssertionsHold host;
        assert host.programs.niri.enable;
        # ログイン画面は greetd の tuigreet。GDM と X サーバーは動かさない。
        assert host.services.greetd.enable;
        assert lib.hasInfix "/bin/tuigreet " host.services.greetd.settings.default_session.command;
        assert lib.hasSuffix "--cmd niri-session" host.services.greetd.settings.default_session.command;
        assert !host.services.displayManager.gdm.enable;
        assert !host.services.xserver.enable;
        assert host.console.useXkbConfig;
        assert host.services.xserver.xkb.layout == "us";
        assert host.services.xserver.xkb.variant == "altgr-intl";
        assert host.services.keyd.enable;
        assert !(host.services.keyd.keyboards.default.settings.main or { } ? leftmeta);
        assert !(host.services.keyd.keyboards.default.settings.main or { } ? rightmeta);
        assert !host.services.desktopManager.gnome.enable;
        assert !(host.home-manager.users ? bob);
        assert !(host.environment.etc ? "niri/config.kdl");
        assert !(host.environment.etc ? "niri/generated.kdl");
        assert lib.hasInfix ''include "generated.kdl"'' personal;
        # 節は1つずつ。同じ節が2つあると Niri は設定を読まない。
        assert count "input {\n" generated == 1;
        assert count "\nbinds {\n" generated == 1;
        assert count "recent-windows {\n" generated == 1;
        assert count "environment {\n" generated == 1;
        assert lib.hasInfix ''layout "us"; variant "altgr-intl"'' generated;
        assert lib.hasInfix ''xcursor-theme "Adwaita"'' generated;
        assert lib.hasInfix "honor-xdg-activation-with-invalid-serial" generated;
        assert lib.hasInfix ''NIXOS_OZONE_WL "1"'' generated;
        assert lib.hasInfix "Mod+Escape allow-inhibiting=false { toggle-keyboard-shortcuts-inhibit; }"
          personal;
        assert lib.hasInfix overlayReleaseBind generated;
        assert lib.hasInfix "Mod+D { toggle-overlay; }" generated;
        assert lib.hasInfix "Mod+Shift+D { toggle-window-overlay; }" generated;
        assert lib.hasInfix "Alt+Tab { next-window; }" generated;
        assert lib.hasInfix "Alt+Shift+Tab { previous-window; }" generated;
        assert lib.hasInfix ''Mod+Tab { next-window scope="overlay"; }'' generated;
        assert lib.hasInfix ''Mod+Shift+Tab { previous-window scope="overlay"; }'' generated;
        assert !(lib.hasInfix "qs-hub-toggle" generated);
        assert count "overlay {\n" generated == 1;
        assert lib.hasInfix ''default-focus-app-id "org.quickshell"'' generated;
        assert lib.hasInfix "draw-border-with-background false" generated;
        # オーバーレイに置くウィンドウはどれも画面共有から隠す。
        assert count "open-in-overlay true" generated == 8;
        assert count "open-in-overlay true\n    block-out-from \"screencast\"" generated == 8;
        assert lib.hasInfix ''match app-id=r#"^org\.quickshell$"# title=r#"^Hub$"#'' generated;
        assert lib.hasInfix ''match app-id=r#"^ng-pin-edit$"#'' generated;
        assert lib.hasInfix ''spawn-at-startup "qml-media-pinboard" "--text-editor" "ng-pin-edit %f"'' generated;
        assert lib.hasInfix ''spawn-at-startup "draft"'' generated;
        # 端末は terminal_exec が決め、Mod+Return とハブは xdg-terminal-exec を通して開く。
        assert lib.hasInfix ''Mod+Return { spawn "xdg-terminal-exec"; }'' personal;
        assert host.environment.etc."xdg/xdg-terminals.list".text == "kitty.desktop\n";
        assert builtins.any (p: (p.pname or "") == "xdg-terminal-exec") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "kitty") host.environment.systemPackages;
        assert lib.hasInfix ''match namespace="^quickshell-hub-notifications$"'' generated;
        assert lib.hasInfix ''block-out-from "screencast"'' generated;
        assert !(lib.hasInfix ''workspace "main"'' generated);
        assert !(lib.hasInfix ''workspace "background"'' generated);
        # 生成設定に個人のホームパスを埋め込まない。
        assert !(lib.hasInfix "/home/" generated);
        assert host.environment.etc ? "xdg/quickshell/hub/overlay.qml";
        assert host.environment.etc ? "xdg/quickshell/hub/HubContent.qml";
        assert host.environment.etc ? "xdg/quickshell/hub/RightColumn.qml";
        assert host.environment.etc ? "xdg/quickshell/hub/NotificationStore.qml";
        assert host.programs.twindesk.enable;
        assert !(alice.xdg.configFile ? "autostart/twindesk-tray.desktop");
        assert lib.hasInfix " --hidden\n" hubOnly.xdg.configFile."autostart/twindesk-tray.desktop".text;
        assert host.services.upower.enable;
        assert !(host.systemd.user.services ? quickshell-hub);
        assert !(host.systemd.user.services ? quickshell-notifications);
        assert host.systemd.user.services.quickshell-overlay-hub.wantedBy == [ "graphical-session.target" ];
        assert !host.systemd.user.services.quickshell-overlay-hub.enableDefaultPath;
        assert lib.hasSuffix "/bin/qs-hub-run overlay.qml" host.systemd.user.services.quickshell-overlay-hub.serviceConfig.ExecStart;
        assert host.systemd.user.services.cliphist-watch.wantedBy == [ "graphical-session.target" ];
        assert !host.systemd.user.services.cliphist-watch.enableDefaultPath;
        assert host.systemd.user.services.kanshi.wantedBy == [ "graphical-session.target" ];
        assert !host.systemd.user.services.kanshi.enableDefaultPath;
        assert lib.hasInfix "kanshictl" host.systemd.user.services.kanshi.serviceConfig.ExecReload;
        assert !(lib.hasInfix "kanshi" generated);
        assert
          etc host "kanshi/config" == builtins.readFile ../../modules/home-manager/gui/kanshi/config;
        assert !(lib.hasInfix "/home/" (etc host "kanshi/config"));
        assert builtins.any (p: (p.pname or "") == "kanshi") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "wdisplays") host.environment.systemPackages;
        assert builtins.any (p: (p.name or "") == "kanshi-switch") host.environment.systemPackages;
        assert builtins.any (p: (p.name or "") == "kanshi-switch-desktop") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "quickshell") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "hhkb-bt-audio") host.services.udev.packages;
        assert builtins.any (p: (p.pname or "") == "cliphist") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "rbw") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "pinentry-qt") host.environment.systemPackages;
        assert builtins.any (p: (p.pname or "") == "fd") host.environment.systemPackages;
        # GNOME の部品の代わりに、polkit は soteria、Secret Service は oo7、SSH エージェントは OpenSSH を使う。
        assert host.security.soteria.enable;
        assert !(host.systemd.user.services ? polkit-gnome-authentication-agent-1);
        assert host.security.wrappers.pkexec.enable;
        assert host.services.oo7.enable;
        assert !host.services.gnome.gnome-keyring.enable;
        assert lib.hasInfix "pam_oo7.so" host.security.pam.services.login.text;
        assert lib.hasInfix "substack login" host.security.pam.services.greetd.text;
        assert host.programs.ssh.startAgent;
        assert lib.hasInfix "Host *\n  AddKeysToAgent yes\n" host.programs.ssh.extraConfig;
        assert !host.services.gnome.gcr-ssh-agent.enable;
        assert !host.programs.niri.useNautilus;
        assert !(builtins.any (
          p:
          builtins.elem (lib.getName p) [
            "nautilus"
            "gdm"
            "gnome-keyring"
          ]
        ) host.services.dbus.packages);
        assert
          lib.sort lib.lessThan (map lib.getName host.xdg.portal.extraPortals) == [
            "oo7-portal"
            "xdg-desktop-portal-cosmic"
            "xdg-desktop-portal-gtk"
          ];
        assert host.xdg.portal.config.niri == {
          default = "gtk";
          "org.freedesktop.impl.portal.FileChooser" = "cosmic";
          "org.freedesktop.impl.portal.ScreenCast" = "cosmic";
          "org.freedesktop.impl.portal.Screenshot" = "cosmic";
          "org.freedesktop.impl.portal.Secret" = "oo7-portal";
        };
        assert alice.xdg.mimeApps.defaultApplications."inode/directory" == [
          "com.system76.CosmicFiles.desktop"
        ];
        # stay_awake があるので、swayidle は自動 suspend を持たず、ロックと消灯だけを行う。
        assert
          !(lib.hasInfix "systemctl suspend" host.systemd.user.services.swayidle.serviceConfig.ExecStart);
        assert lib.hasInfix "before-sleep" host.systemd.user.services.swayidle.serviceConfig.ExecStart;
        assert lib.hasInfix " lock '" host.systemd.user.services.swayidle.serviceConfig.ExecStart;
        assert !(host.systemd.user.services ? vicinae);
        assert !(lib.hasInfix "niri-toggle-floating" generated);
        assert !(builtins.any (p: (p.name or "") == "niri-toggle-floating") host.environment.systemPackages);
        assert alice.xdg.configFile ? "niri/config.kdl";
        assert alice.xdg.configFile."niri/generated.kdl".text == generated;
        assert alice.xdg.configFile ? "quickshell/hub";
        assert hasLauncher alice "draft";
        assert hasLauncher alice "ng-pin-edit";
        assert alice.xdg.configFile ? "kanshi";
        assert alice.dconf.settings."network/cycles/wdisplays".save-kanshi-config;
        assert alice.gtk.enable && alice.gtk.colorScheme == "dark";
        assert alice.home.pointerCursor.name == "Adwaita";
        assert host.fonts.fontconfig.defaultFonts.sansSerif == [
          "IBM Plex Sans JP"
          "Noto Sans CJK JP"
        ];
        assert host.fonts.fontconfig.aliases."system-ui".binding == "strong";
        assert host.fonts.fontconfig.aliases."system-ui".prefer == host.fonts.fontconfig.defaultFonts.sansSerif;
        assert host.fonts.fontconfig.aliases."Yu Mincho".accept == host.fonts.fontconfig.defaultFonts.serif;
        assert host.fonts.fontconfig.aliases."Menlo".accept == host.fonts.fontconfig.defaultFonts.monospace;
        assert alice.fonts.fontconfig.defaultFonts.sansSerif == [
          "IBM Plex Sans JP"
          "Noto Sans CJK JP"
        ];
        assert alice.fonts.fontconfig.configFile.aliases.enable;
        assert alice.fonts.fontconfig.configFile.aliases.priority == 53;
        assert alice.xdg.configFile ? "fontconfig/conf.d/53-hm-aliases.conf";
        pkgs.runCommand "niri-contracts" { } ''
          grep -Fq '<alias binding="strong">' ${alice.fonts.fontconfig.configFile.aliases.source}
          grep -Fq '<family>system-ui</family>' ${alice.fonts.fontconfig.configFile.aliases.source}
          grep -Fq '<family>Yu Mincho</family>' ${alice.fonts.fontconfig.configFile.aliases.source}
          grep -Fq '<family>Menlo</family>' ${alice.fonts.fontconfig.configFile.aliases.source}
          echo "niri contracts passed" > "$out"
        ''
      );
    })
    // {
      elements = [
        "audio_controls"
        "blueman_applet"
        "checkout"
        "cosmic_files"
        "desktop"
        "desktop_appearance"
        "display_layout"
        "dotfiles_mode"
        "greetd"
        "gui"
        "keyd"
        "kitty"
        "niri"
        "niri_config"
        "gui_apps"
        "nm_applet"
        "niri_overlay"
        "quickshell_hub_base"
        "restore_desktop_session"
        "stay_awake"
        "swaybg"
        "swayidle"
        "swaylock"
        "terminal_exec"
        "twindesk"
        "xkb"
      ];
    };

  niri-hosts =
    (lib.lazyDerivation {
      derivation = (
        assert !desktop.services.desktopManager.gnome.enable;
        assert !spin713.services.desktopManager.gnome.enable;
        assert !(desktop.systemd.services ? gnome-remote-desktop);
        assert !(builtins.any (r: r.from == 1714) desktop.networking.firewall.allowedTCPPortRanges);
        assert !(builtins.any (r: r.from == 1714) spin713.networking.firewall.allowedUDPPortRanges);
        assert !(builtins.any (r: r.from == 3389) desktop.networking.firewall.allowedTCPPortRanges);
        assert !desktop.services.sunshine.enable;
        assert !spin713.services.sunshine.enable;
        assert builtins.any (p: (p.pname or "") == "waypipe") desktopUser.home.packages;
        assert builtins.any (p: (p.pname or "") == "xwayland-satellite") desktopUser.home.packages;
        assert !(builtins.any (p: (p.pname or "") == "waypipe") desktop.environment.systemPackages);
        assert hasLauncher spin713User "remote-desktop";
        assert !(hasLauncher desktopUser "remote-desktop");
        assert !(desktop.home-manager.users ? mase);
        assert !(desktop.environment.etc ? "niri/config.kdl");
        assert !(desktop.environment.etc ? "niri/generated.kdl");
        assert desktop.environment.etc ? "xdg/quickshell/hub/shell.qml";
        assert desktop.environment.etc ? "kanshi/config";
        assert desktopUser.xdg.configFile ? "kanshi";
        assert spin713User.xdg.configFile ? "kanshi";
        # 配置の保存と復元は Dev モードでもハブでもなく、ローカルの状態だけを持つ user service が受け持つ。
        assert builtins.all (
          user:
          user.xdg.configFile ? "systemd/user/niri-session-restore.service"
          && user.xdg.configFile."systemd/user/niri.service.d/30-niri-session-restore.conf".text
            == "[Unit]\nWants=niri-session-restore.service\n"
          && !(user.systemd.user.services ? niri-session-restore)
          && builtins.any (p: (p.name or "") == "niri-session-restore") user.home.packages
        ) [ desktopUser spin713User ];
        assert lib.hasInfix overlayReleaseBind
          desktopUser.xdg.configFile."niri/generated.kdl".text;
        assert lib.hasInfix overlayReleaseBind
          spin713User.xdg.configFile."niri/generated.kdl".text;
        # スクラッチパッドのキー・ウィンドウルール・コマンドは配らず、ng 本体は残す。
        assert builtins.all (
          host:
          let
            user = host.home-manager.users.pomu;
            generated = user.xdg.configFile."niri/generated.kdl".text;
          in
          !(lib.hasInfix "ng-draft" generated)
          && !(lib.hasInfix "niri-toggle-floating" generated)
          && !(hasLauncher user "niri-ng-draft")
          && !(builtins.any (p: (p.name or "") == "niri-toggle-floating") host.environment.systemPackages)
          && builtins.any (p: (p.pname or "") == "ng") user.home.packages
        ) [ desktop spin713 ];
        assert !(lib.hasInfix "/home/" desktopUser.xdg.configFile."niri/generated.kdl".text);
        # 単一インスタンスのアプリはオーバーレイの spawn-at-startup が起動し、XDG Autostart では起動しない。
        assert !(desktopUser.xdg.configFile ? "autostart/sticky-notes.desktop");
        assert !(desktopUser.xdg.configFile ? "autostart/thunderbird.desktop");
        assert !(desktopUser.xdg.configFile ? "autostart/discord.desktop");
        assert !(desktopUser.xdg.configFile ? "autostart/twindesk-tray.desktop");
        assert !(spin713User.xdg.configFile ? "autostart/twindesk-tray.desktop");
        assert builtins.any (p: (p.pname or "") == "thunderbird") desktopUser.home.packages;
        assert builtins.all (
          host:
          let
            user = host.home-manager.users.pomu;
            generated = user.xdg.configFile."niri/generated.kdl".text;
          in
          !(user.xdg.configFile ? "autostart/slack.desktop")
          && !(user.home.file ? ".local/share/applications/slack.desktop")
          && user.xdg.mimeApps.defaultApplications."x-scheme-handler/slack" == [ "slack.desktop" ]
          && builtins.any (p: (p.pname or "") == "slack") user.home.packages
          && builtins.any (p: (p.pname or "") == "qml-media-pinboard") host.environment.systemPackages
          && lib.hasInfix ''spawn-at-startup "slack" "--ozone-platform=wayland"'' generated
          && lib.hasInfix ''match app-id=r#"(?i)^slack$"#'' generated
        ) [ desktop spin713 ];
        assert desktop.services.xserver.xkb.layout == "us" && desktop.services.xserver.xkb.variant == "altgr-intl";
        assert spin713.services.xserver.xkb.layout == "us" && spin713.services.xserver.xkb.variant == "altgr-intl";
        # desktop は眠らない。spin713 は放置すると suspend する。
        assert
          !(lib.hasInfix "systemctl suspend" desktop.systemd.user.services.swayidle.serviceConfig.ExecStart);
        assert lib.hasInfix "systemctl suspend"
          spin713.systemd.user.services.swayidle.serviceConfig.ExecStart;
        # desktop は Niri のアニメーションを残して既定出力の monitor でエコーキャンセルし、spin713 はアニメーションを切って仮想スピーカーを経由する。
        assert !(lib.hasInfix "animations {" desktopUser.xdg.configFile."niri/generated.kdl".text);
        assert lib.hasInfix "animations {\n    off\n}" spin713User.xdg.configFile."niri/generated.kdl".text;
        assert
          (builtins.head desktop.services.pipewire.extraConfig.pipewire."93-echo-cancel"."context.modules")
          .args."monitor.mode";
        assert
          !(builtins.head spin713.services.pipewire.extraConfig.pipewire."93-echo-cancel"."context.modules")
          .args."monitor.mode";
        pkgs.runCommand "niri-hosts" { } ''
          for unit in ${desktopUser.xdg.configFile."systemd/user/niri-session-restore.service".source} ${spin713User.xdg.configFile."systemd/user/niri-session-restore.service".source}; do
            grep -qx 'After=niri.service' "$unit"
            grep -qx 'After=kanshi.service' "$unit"
            grep -qx 'Requisite=niri.service' "$unit"
            grep -qx 'PartOf=niri.service' "$unit"
            grep -qx 'ConditionEnvironment=NIRI_SOCKET' "$unit"
            grep -qx 'UMask=0077' "$unit"
            exec_start=$(sed -n 's/^ExecStart=//p' "$unit")
            set -- $exec_start
            [ "$2" = --config ] && [ "$4" = run ]
            ${pkgs.jq}/bin/jq -e '.skip_spawn_apps as $s | all("discord", "Slack", "slack", "thunderbird", "twindesk", "org.quickshell", "draft", "qml-media-pinboard", "ng-pin-edit"; . as $a | $s | index($a))' "$3" >/dev/null
          done
          echo "niri hosts passed" > "$out"
        ''
      );
    })
    // {
      hosts = [
        "nixos-desktop"
        "nixos-spin713"
      ];
    };

  niri-convertible-contracts =
    (lib.lazyDerivation {
      derivation = (
        let
          host = nixosHost "test-niri-convertible";
          generated = host.home-manager.users.alice.xdg.configFile."niri/generated.kdl".text;
        in
        assert systemAssertionsHold host;
        assert host.services.iio-niri.enable;
        assert host.hardware.sensor.iio.enable;
        assert builtins.any (p: (p.pname or "") == "brightnessctl") host.environment.systemPackages;
        assert builtins.any (p: (p.name or "") == "niri-rotate") host.environment.systemPackages;
        assert lib.hasInfix ''map-to-output "eDP-1"'' generated;
        assert lib.hasInfix "XF86ScreenSaver" generated;
        assert lib.hasInfix "XF86KbdBrightnessUp" generated;
        assert lib.hasInfix ''Alt+XF86Reload { spawn "niri-rotate" "cw"; }'' generated;
        assert host.home-manager.users.alice.xdg.desktopEntries ? niri-auto-rotate;
        assert spin713.services.iio-niri.enable;
        pkgs.runCommand "niri-convertible-contracts" { } ''
          echo "niri convertible contracts passed" > "$out"
        ''
      );
    })
    // {
      elements = [
        "has_orientation_sensor"
        "iio_niri"
        "niri_config"
      ];
    };

  niri-config-syntax =
    (lib.lazyDerivation {
      derivation =
        if system != "x86_64-linux" then
          pkgs.runCommand "niri-config-syntax-skipped" { } "touch $out"
        else
          let
            hosts = map nixosHost [
              "test-niri-config"
              "test-niri"
              "test-niri-convertible"
              "test-niri-hub"
              "test-niri-modular"
            ];
            validateUser =
              userName: host:
              let
                generated = pkgs.writeText "generated.kdl"
                  host.home-manager.users.${userName}.xdg.configFile."niri/generated.kdl".text;
                personalConfig = pkgs.writeText "personal.kdl" (
                  builtins.replaceStrings [ ''include "generated.kdl"'' ] [ ''include "${generated}"'' ] (
                    builtins.readFile ../../modules/home-manager/gui/niri/config.kdl
                  )
                );
              in
              ''
                ${lib.getExe host.programs.niri.package} validate -c ${personalConfig}
              '';
          in
          pkgs.runCommand "niri-config-syntax" { } ''
            ${lib.concatMapStrings (validateUser "alice") hosts}
            ${validateUser "pomu" desktop}
            ${validateUser "pomu" spin713}
            touch "$out"
          '';
    })
    // {
      elements = [
        "niri"
        "niri_config"
        "niri_floating_toggle"
        "niri_ng_draft"
        "niri_no_animations"
        "niri_overlay"
        "quickshell_hub"
        "quickshell_hub_base"
        "desktop"
        "iio_niri"
        "keyd"
        "xkb"
      ];
    };

  niri-floating-toggle =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "niri-floating-toggle"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            TOGGLE_FLOATING_SCRIPT=${../../modules/home-manager/gui/niri/toggle-floating.py} python ${../niri-floating-toggle.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "niri_floating_toggle" ];
    };

  niri-ng-draft =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "niri-ng-draft"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            NG_DRAFT_SCRIPT=${../../modules/home-manager/gui/niri/ng-draft.py} python ${../niri-ng-draft.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "niri_ng_draft" ];
    };

  niri-rotate =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "niri-rotate"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            NIRI_ROTATE_SCRIPT=${../../modules/home-manager/gui/niri/rotate.py} python ${../niri-rotate.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "iio_niri" ];
    };

  quickshell-hub =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "quickshell-hub"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            HUB_VAULT_SCRIPT=${../../modules/home-manager/gui/quickshell/hub-vault.py} python ${../quickshell-hub.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "quickshell_hub_base" ];
    };

  niri-session-restore =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "niri-session-restore"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            NIRI_SESSION_RESTORE_SCRIPT=${../../modules/home-manager/gui/niri/session-restore.py} python -W error::ResourceWarning ${../niri-session-restore.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "restore_desktop_session" ];
    };

  kanshi-switch =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "kanshi-switch"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            KANSHI_SWITCH_SCRIPT=${../../modules/home-manager/gui/kanshi-switch.py} python ${../kanshi-switch.py}
            touch "$out"
          '';
    })
    // {
      elements = [ "display_layout" ];
    };

  niri-brightness-step =
    (lib.lazyDerivation {
      derivation =
        let
          host = nixosHost "test-niri";
          generated = host.home-manager.users.alice.xdg.configFile."niri/generated.kdl".text;
          helper = lib.findFirst (p: (p.name or "") == "niri-brightness-step") null host.environment.systemPackages;
        in
        assert lib.hasInfix ''XF86MonBrightnessUp allow-when-locked=true { spawn "niri-brightness-step" "up"; }'' generated;
        assert lib.hasInfix ''XF86MonBrightnessDown allow-when-locked=true { spawn "niri-brightness-step" "down"; }'' generated;
        assert helper != null;
        pkgs.runCommand "niri-brightness-step-test" { } ''
          export XDG_RUNTIME_DIR="$PWD/runtime"
          mkdir "$XDG_RUNTIME_DIR"
          brightnessctl() {
            if [[ "$*" == "--class=backlight --machine-readable info" ]]; then
              local value=$current
              if [[ -n "''${test_state:-}" ]]; then
                value=$(<"$test_state")
                # 連打で、書き込み前にもう一方の読み取りが走る時間を作る。
                sleep 0.5
              fi
              printf 'test-backlight,backlight,%s,0%%,%s\n' "$value" "$maximum"
            elif [[ "$*" == "--class=backlight --device=test-backlight --quiet set $5" ]]; then
              if [[ -n "''${test_state:-}" ]]; then
                printf '%s\n' "$5" > "$test_state"
              else
                printf '%s\n' "$5"
              fi
            else
              return 1
            fi
          }
          export -f brightnessctl
          check() {
            local actual
            actual=$(current="$1" maximum="$2" ${helper}/bin/niri-brightness-step "$3")
            if [[ "$actual" != "$4" ]]; then
              printf 'current=%s max=%s direction=%s: expected [%s], got [%s]\n' "$1" "$2" "$3" "$4" "$actual" >&2
              return 1
            fi
          }
          # spin713 と同じ最大値。境界と、スライダーで中間値にした場合を確かめる。
          check 0 1500 up 15
          check 15 1500 up 75
          check 75 1500 up 150
          check 150 1500 up 225
          check 225 1500 down 150
          check 150 1500 down 75
          check 75 1500 down 15
          check 15 1500 down 0
          check 14 1500 up 15
          check 16 1500 down 15
          check 0 1500 down ""
          check 1500 1500 up ""
          # 複数の % が同じ実輝度に丸められても、次の実輝度へ進める。
          check 0 10 up 1
          check 1 10 down 0

          # 上げるキーを連打しても、1% から 5% を経て 10% まで進む。
          export test_state="$PWD/brightness" current=15 maximum=1500
          printf '%s\n' 15 > "$test_state"
          ${helper}/bin/niri-brightness-step up &
          first=$!
          ${helper}/bin/niri-brightness-step up &
          second=$!
          wait "$first"
          wait "$second"
          actual=$(<"$test_state")
          if [[ "$actual" != 150 ]]; then
            printf 'Two overlapping up requests: expected 150, got %s\n' "$actual" >&2
            exit 1
          fi
          touch "$out"
        '';
    })
    // {
      elements = [ "audio_controls" ];
    };

  hhkb-bt-audio =
    (lib.lazyDerivation {
      derivation =
        if pkgs.stdenv.hostPlatform.isLinux then
          pkgs.callPackage ../../packages/hhkb-bt-audio { }
        else
          pkgs.runCommand "hhkb-bt-audio-skipped" { } "touch $out";
    })
    // {
      elements = [ "audio_controls" ];
    };
}
